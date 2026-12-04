//
//  DirectoryScannerService.swift
//  SmartDiskCleaner
//

import Foundation
import os

/// Progress and completion events streamed from `DirectoryScannerService`.
nonisolated enum ScanStreamEvent: Sendable {
    case progress(path: String, fraction: Double, itemsFound: Int, totalBytes: Int64)
    case completed([ScannedNodeData], ScanReport)
    case cancelled
}

/// Asynchronous parallel scanner that discovers developer caches, creative caches, logs,
/// stale downloads, unused apps, and user-selected custom directories.
///
/// Threading model: the actor only orchestrates. All filesystem crawling happens inside
/// `nonisolated static` functions executed by a *bounded* `TaskGroup` at `.utility` priority, so the
/// main thread (render loop) is never blocked and the cooperative pool is never fully saturated.
actor DirectoryScannerService {
    private static let logger = Logger(
        subsystem: AppConfig.bundleIdentifier,
        category: "DirectoryScannerService"
    )

    private struct DirectoryTargetSpec: Sendable {
        let name: String
        let url: URL
        let category: ScanCategory
        let safetyRating: SafetyRating
        let expandImmediateChildren: Bool
        let excludedChildNames: Set<String>
        let detailNote: String?

        init(
            name: String,
            url: URL,
            category: ScanCategory,
            safetyRating: SafetyRating,
            expandImmediateChildren: Bool = true,
            excludedChildNames: Set<String> = [],
            detailNote: String? = nil
        ) {
            self.name = name
            self.url = url
            self.category = category
            self.safetyRating = safetyRating
            self.expandImmediateChildren = expandImmediateChildren
            self.excludedChildNames = excludedChildNames
            self.detailNote = detailNote
        }
    }

    private enum ScanJob: Sendable {
        case directory(DirectoryTargetSpec)
        case versionedSubfolders(
            name: String,
            parentURL: URL,
            subpathComponent: String,
            category: ScanCategory,
            safetyRating: SafetyRating,
            detailNote: String
        )
        case unavailableSimulators
        case staleDownloads
        case unusedApps
    }

    /// Lock-protected, genuinely `Sendable` progress + diagnostics aggregator shared by all scan tasks.
    private final class ProgressAggregator: CrawlObserving, Sendable {
        private struct State {
            var completedJobs: Int = 0
            var itemsFound: Int = 0
            var totalBytes: Int64 = 0
            var lastEmitTime: ContinuousClock.Instant?
            var restrictedPaths: Set<String> = []
        }

        private static let maxTrackedRestrictedPaths = 500

        private let totalJobs: Int
        private let lock = OSAllocatedUnfairLock(initialState: State())
        private let continuation: AsyncStream<ScanStreamEvent>.Continuation

        init(totalJobs: Int, continuation: AsyncStream<ScanStreamEvent>.Continuation) {
            self.totalJobs = max(1, totalJobs)
            self.continuation = continuation
        }

        func emitPath(_ path: String, force: Bool = false) {
            let now = ContinuousClock.now
            let snapshot: (Double, Int, Int64)? = lock.withLock { state in
                if !force, let last = state.lastEmitTime, last.duration(to: now) < .milliseconds(45) {
                    return nil
                }
                state.lastEmitTime = now
                let fraction = min(0.98, Double(state.completedJobs) / Double(totalJobs))
                return (fraction, state.itemsFound, state.totalBytes)
            }
            if let snapshot {
                continuation.yield(
                    .progress(
                        path: path,
                        fraction: snapshot.0,
                        itemsFound: snapshot.1,
                        totalBytes: snapshot.2
                    )
                )
            }
        }

        func recordJobCompletion(path: String, addedItems: Int, addedBytes: Int64) {
            let snapshot: (Double, Int, Int64) = lock.withLock { state in
                state.completedJobs += 1
                state.itemsFound += addedItems
                state.totalBytes += addedBytes
                state.lastEmitTime = ContinuousClock.now
                let fraction = min(0.99, Double(state.completedJobs) / Double(totalJobs))
                return (fraction, state.itemsFound, state.totalBytes)
            }
            continuation.yield(
                .progress(
                    path: path,
                    fraction: snapshot.0,
                    itemsFound: snapshot.1,
                    totalBytes: snapshot.2
                )
            )
        }

        // MARK: CrawlObserving

        func crawlDidVisit(path: String) {
            emitPath(path)
        }

        func crawlDidSkipRestricted(path: String) {
            let isNew: Bool = lock.withLock { state in
                guard state.restrictedPaths.count < Self.maxTrackedRestrictedPaths else { return false }
                return state.restrictedPaths.insert(path).inserted
            }
            if isNew {
                DirectoryScannerService.logger.notice(
                    "Skipped (macOS permission denied — Full Disk Access likely required): \(path, privacy: .public)"
                )
            }
        }

        func reportSnapshot() -> ScanReport {
            lock.withLock { state in
                ScanReport(
                    restrictedPathCount: state.restrictedPaths.count,
                    restrictedPathSamples: Array(state.restrictedPaths.sorted().prefix(8))
                )
            }
        }
    }

    private let cliRunner = CLIProcessRunner()
    private let spotlightService = SpotlightQueryService()

    /// Starts a comprehensive Quick Scan across all supported macOS developer, creative,
    /// system, download, and application targets.
    nonisolated func startQuickScan(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> AsyncStream<ScanStreamEvent> {
        AsyncStream(ScanStreamEvent.self, bufferingPolicy: .bufferingNewest(256)) { continuation in
            let scanTask = Task(priority: .utility) { [weak self] in
                guard let self else {
                    continuation.yield(.cancelled)
                    continuation.finish()
                    return
                }
                await self.executeQuickScan(homeDirectory: homeDirectory, continuation: continuation)
            }

            continuation.onTermination = { _ in
                scanTask.cancel()
            }
        }
    }

    /// Starts a Custom / Manual Scan of one or more user-selected folders, strictly
    /// enforcing the un-bypassable credential and system blacklist.
    nonisolated func startManualScan(
        directories: [URL],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> AsyncStream<ScanStreamEvent> {
        AsyncStream(ScanStreamEvent.self, bufferingPolicy: .bufferingNewest(256)) { continuation in
            let scanTask = Task(priority: .utility) { [weak self] in
                guard let self else {
                    continuation.yield(.cancelled)
                    continuation.finish()
                    return
                }
                await self.executeManualScan(
                    directories: directories,
                    homeDirectory: homeDirectory,
                    continuation: continuation
                )
            }

            continuation.onTermination = { _ in
                scanTask.cancel()
            }
        }
    }

    // MARK: - Quick Scan Orchestration

    private func executeQuickScan(
        homeDirectory: URL,
        continuation: AsyncStream<ScanStreamEvent>.Continuation
    ) async {
        let jobs = buildQuickScanJobs(homeDirectory: homeDirectory)
        let aggregator = ProgressAggregator(totalJobs: jobs.count, continuation: continuation)
        aggregator.emitPath("Preparing scan targets…", force: true)

        let runner = cliRunner
        let spotlight = spotlightService

        // Bounded concurrency: crawls are synchronous I/O, so never occupy every cooperative thread.
        let maxConcurrentJobs = max(2, min(jobs.count, ProcessInfo.processInfo.activeProcessorCount - 1))

        let operation: @Sendable (ScanJob) async -> ScannedNodeData? = { job in
            if Task.isCancelled { return nil }
            return await Self.runJob(
                job,
                homeDirectory: homeDirectory,
                cliRunner: runner,
                spotlightService: spotlight,
                aggregator: aggregator
            )
        }

        var discoveredNodes: [ScannedNodeData] = []

        await withTaskGroup(of: ScannedNodeData?.self) { group in
            var pendingJobs = jobs.makeIterator()
            var launched = 0

            while launched < maxConcurrentJobs, let job = pendingJobs.next() {
                group.addTask(priority: .utility) { await operation(job) }
                launched += 1
            }

            while let result = await group.next() {
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                if let node = result, node.totalBytes > 0 {
                    discoveredNodes.append(node)
                }
                if let job = pendingJobs.next() {
                    group.addTask(priority: .utility) { await operation(job) }
                }
            }
        }

        if Task.isCancelled {
            continuation.yield(.cancelled)
            continuation.finish()
            return
        }

        let groupedTree = Self.buildGroupedTree(from: discoveredNodes, homeDirectory: homeDirectory)
        let totalBytes = groupedTree.reduce(0) { $0 + $1.totalBytes }
        let totalLeaves = groupedTree.reduce(0) { $0 + Self.countLeaves($1) }

        continuation.yield(
            .progress(
                path: "Finalizing results…",
                fraction: 1.0,
                itemsFound: totalLeaves,
                totalBytes: totalBytes
            )
        )
        continuation.yield(.completed(groupedTree, aggregator.reportSnapshot()))
        continuation.finish()
    }

    private func buildQuickScanJobs(homeDirectory: URL) -> [ScanJob] {
        func home(_ relative: String) -> URL {
            homeDirectory.appendingPathComponent(relative)
        }

        return [
            // Xcode & Apple Dev
            .directory(DirectoryTargetSpec(
                name: "Xcode DerivedData",
                url: home("Library/Developer/Xcode/DerivedData"),
                category: .xcode,
                safetyRating: .safeToRebuild,
                detailNote: "Intermediate build artifacts and indexes"
            )),
            .directory(DirectoryTargetSpec(
                name: "Xcode Archives",
                url: home("Library/Developer/Xcode/Archives"),
                category: .xcode,
                safetyRating: .reviewRecommended,
                detailNote: "Historical .xcarchive release builds"
            )),
            .directory(DirectoryTargetSpec(
                name: "iOS DeviceSupport",
                url: home("Library/Developer/Xcode/iOS DeviceSupport"),
                category: .xcode,
                safetyRating: .safeToRebuild,
                detailNote: "Debug symbols extracted from connected iOS devices"
            )),
            .unavailableSimulators,

            // Android & Gradle
            .directory(DirectoryTargetSpec(
                name: "Gradle Caches",
                url: home(".gradle/caches"),
                category: .android,
                safetyRating: .safeToRebuild,
                detailNote: "Cached Gradle dependencies and transform outputs"
            )),
            .directory(DirectoryTargetSpec(
                name: "Gradle Daemon Logs",
                url: home(".gradle/daemon"),
                category: .android,
                safetyRating: .safeToRebuild,
                detailNote: "Background Gradle daemon logs"
            )),
            .directory(DirectoryTargetSpec(
                name: "Android SDK System Images",
                url: home("Library/Android/sdk/system-images"),
                category: .android,
                safetyRating: .reviewRecommended,
                detailNote: "Emulator API system images"
            )),

            // Package Managers
            .directory(DirectoryTargetSpec(
                name: "npm Cache",
                url: home(".npm/_cacache"),
                category: .packageManagers,
                safetyRating: .safeToRebuild,
                expandImmediateChildren: false,
                detailNote: "Content-addressable npm package cache"
            )),
            .directory(DirectoryTargetSpec(
                name: "Yarn Cache",
                url: home(".yarn/cache"),
                category: .packageManagers,
                safetyRating: .safeToRebuild,
                expandImmediateChildren: false,
                detailNote: "Local Yarn archive cache"
            )),
            .directory(DirectoryTargetSpec(
                name: "pnpm Store",
                url: home(".pnpm-store"),
                category: .packageManagers,
                safetyRating: .safeToRebuild,
                expandImmediateChildren: false,
                detailNote: "Global pnpm package store"
            )),
            .directory(DirectoryTargetSpec(
                name: "Homebrew Cache",
                url: home("Library/Caches/Homebrew"),
                category: .packageManagers,
                safetyRating: .safeToRebuild,
                detailNote: "Downloaded Homebrew bottles and tarballs"
            )),
            .directory(DirectoryTargetSpec(
                name: "CocoaPods Cache",
                url: home("Library/Caches/CocoaPods"),
                category: .packageManagers,
                safetyRating: .safeToRebuild,
                detailNote: "Cached CocoaPods specs and pods"
            )),
            .directory(DirectoryTargetSpec(
                name: "Swift Package Manager Cache",
                url: home("Library/Caches/org.swift.swiftpm"),
                category: .packageManagers,
                safetyRating: .safeToRebuild,
                detailNote: "Downloaded SwiftPM repositories and manifests"
            )),

            // Creative Tools & Game Engines
            .directory(DirectoryTargetSpec(
                name: "Adobe Premiere / AE Media Cache",
                url: home("Library/Application Support/Adobe/Common/Media Cache Files"),
                category: .creativeTools,
                safetyRating: .safeToRebuild,
                detailNote: "Conformed audio and peak waveform files"
            )),
            .versionedSubfolders(
                name: "After Effects Disk Cache",
                parentURL: home("Library/Caches/Adobe/After Effects"),
                subpathComponent: "Disk Cache",
                category: .creativeTools,
                safetyRating: .safeToRebuild,
                detailNote: "Intermediate After Effects render frames"
            ),
            .directory(DirectoryTargetSpec(
                name: "DaVinci Resolve CacheClip",
                url: home("Movies/CacheClip"),
                category: .creativeTools,
                safetyRating: .safeToRebuild,
                detailNote: "Timeline node render cache clips"
            )),
            .directory(DirectoryTargetSpec(
                name: "DaVinci Resolve Support CacheClip",
                url: home("Library/Application Support/Blackmagic Design/DaVinci Resolve/CacheClip"),
                category: .creativeTools,
                safetyRating: .safeToRebuild,
                detailNote: "DaVinci Resolve render cache clips"
            )),
            .versionedSubfolders(
                name: "Blender Cache",
                parentURL: home("Library/Application Support/Blender"),
                subpathComponent: "cache",
                category: .creativeTools,
                safetyRating: .safeToRebuild,
                detailNote: "Blender physics and render caches"
            ),
            .directory(DirectoryTargetSpec(
                name: "Unreal Engine DerivedDataCache",
                url: home("Library/Application Support/Epic/UnrealEngine/Common/DerivedDataCache"),
                category: .creativeTools,
                safetyRating: .safeToRebuild,
                detailNote: "Compiled Unreal Engine shader cache"
            )),
            .directory(DirectoryTargetSpec(
                name: "Unity Global Cache",
                url: home("Library/Unity/cache"),
                category: .creativeTools,
                safetyRating: .safeToRebuild,
                detailNote: "Unity Package Manager global cache"
            )),

            // System & Logs
            .directory(DirectoryTargetSpec(
                name: "User Logs",
                url: home("Library/Logs"),
                category: .systemLogs,
                safetyRating: .safeToRebuild,
                excludedChildNames: ["DiagnosticReports"],
                detailNote: "Application runtime log files"
            )),
            .directory(DirectoryTargetSpec(
                name: "Diagnostic & Crash Reports",
                url: home("Library/Logs/DiagnosticReports"),
                category: .systemLogs,
                safetyRating: .safeToRebuild,
                detailNote: "Temporary crash and diagnostic reports"
            )),

            // Stale Downloads & Unused Apps
            .staleDownloads,
            .unusedApps
        ]
    }

    private nonisolated static func runJob(
        _ job: ScanJob,
        homeDirectory: URL,
        cliRunner: CLIProcessRunner,
        spotlightService: SpotlightQueryService,
        aggregator: ProgressAggregator
    ) async -> ScannedNodeData? {
        switch job {
        case .directory(let spec):
            let displayPath = AppConfig.displayPath(for: spec.url, homeDirectory: homeDirectory)
            aggregator.emitPath(displayPath)
            let node = scanDirectoryTarget(spec, homeDirectory: homeDirectory, aggregator: aggregator)
            aggregator.recordJobCompletion(
                path: displayPath,
                addedItems: node.map { countLeaves($0) } ?? 0,
                addedBytes: node?.totalBytes ?? 0
            )
            return node

        case .versionedSubfolders(let name, let parentURL, let subpathComponent, let category, let safetyRating, let detailNote):
            let displayPath = AppConfig.displayPath(for: parentURL, homeDirectory: homeDirectory)
            aggregator.emitPath(displayPath)
            let node = scanVersionedSubfolders(
                name: name,
                parentURL: parentURL,
                subpathComponent: subpathComponent,
                category: category,
                safetyRating: safetyRating,
                detailNote: detailNote,
                homeDirectory: homeDirectory,
                aggregator: aggregator
            )
            aggregator.recordJobCompletion(
                path: displayPath,
                addedItems: node.map { countLeaves($0) } ?? 0,
                addedBytes: node?.totalBytes ?? 0
            )
            return node

        case .unavailableSimulators:
            let pathLabel = "~/Library/Developer/CoreSimulator/Devices (Unavailable)"
            aggregator.emitPath(pathLabel)
            let node = await scanUnavailableSimulators(homeDirectory: homeDirectory, cliRunner: cliRunner)
            aggregator.recordJobCompletion(
                path: pathLabel,
                addedItems: node.map { countLeaves($0) } ?? 0,
                addedBytes: node?.totalBytes ?? 0
            )
            return node

        case .staleDownloads:
            let pathLabel = "~/Downloads"
            aggregator.emitPath(pathLabel)
            let node = scanStaleDownloads(homeDirectory: homeDirectory, aggregator: aggregator)
            aggregator.recordJobCompletion(
                path: pathLabel,
                addedItems: node.map { countLeaves($0) } ?? 0,
                addedBytes: node?.totalBytes ?? 0
            )
            return node

        case .unusedApps:
            let pathLabel = "/Applications (Spotlight Last-Used Metadata)"
            aggregator.emitPath(pathLabel)
            let node = await scanUnusedApps(
                homeDirectory: homeDirectory,
                spotlightService: spotlightService,
                aggregator: aggregator
            )
            aggregator.recordJobCompletion(
                path: pathLabel,
                addedItems: node.map { countLeaves($0) } ?? 0,
                addedBytes: node?.totalBytes ?? 0
            )
            return node
        }
    }

    // MARK: - Individual Target Scanners

    private nonisolated static func scanDirectoryTarget(
        _ spec: DirectoryTargetSpec,
        homeDirectory: URL,
        aggregator: ProgressAggregator
    ) -> ScannedNodeData? {
        guard !Task.isCancelled else { return nil }
        guard !AppConfig.isProtectedPath(spec.url, homeDirectory: homeDirectory) else { return nil }
        guard FileManager.default.fileExists(atPath: spec.url.path) else { return nil }

        let defaultSelected = (spec.safetyRating == .safeToRebuild)

        if !spec.expandImmediateChildren {
            let size = DirectorySizeCalculator.calculateSize(
                of: spec.url,
                homeDirectory: homeDirectory,
                observer: aggregator
            )
            guard size > 0 else { return nil }
            return ScannedNodeData(
                name: spec.name,
                url: spec.url,
                sizeInBytes: size,
                category: spec.category,
                safetyRating: spec.safetyRating,
                isSelected: defaultSelected,
                detailNote: spec.detailNote,
                children: nil
            )
        }

        let entries = DirectoryListing.children(
            of: spec.url,
            homeDirectory: homeDirectory,
            observer: aggregator
        )

        var childNodes: [ScannedNodeData] = []

        for entryURL in entries {
            if Task.isCancelled { return nil }
            if spec.excludedChildNames.contains(entryURL.lastPathComponent) { continue }
            if AppConfig.isProtectedPath(entryURL, homeDirectory: homeDirectory) { continue }

            aggregator.emitPath(AppConfig.displayPath(for: entryURL, homeDirectory: homeDirectory))

            let size = DirectorySizeCalculator.calculateSize(
                of: entryURL,
                homeDirectory: homeDirectory,
                observer: aggregator
            )
            guard size > 0 else { continue }

            childNodes.append(
                ScannedNodeData(
                    name: entryURL.lastPathComponent,
                    url: entryURL,
                    sizeInBytes: size,
                    category: spec.category,
                    safetyRating: spec.safetyRating,
                    isSelected: defaultSelected,
                    detailNote: nil,
                    children: nil
                )
            )
        }

        guard !childNodes.isEmpty else { return nil }
        childNodes.sort { $0.sizeInBytes > $1.sizeInBytes }

        let totalSize = childNodes.reduce(0) { $0 + $1.sizeInBytes }
        return ScannedNodeData(
            name: spec.name,
            url: spec.url,
            sizeInBytes: totalSize,
            category: spec.category,
            safetyRating: spec.safetyRating,
            isSelected: defaultSelected,
            detailNote: spec.detailNote,
            children: childNodes
        )
    }

    private nonisolated static func scanVersionedSubfolders(
        name: String,
        parentURL: URL,
        subpathComponent: String,
        category: ScanCategory,
        safetyRating: SafetyRating,
        detailNote: String,
        homeDirectory: URL,
        aggregator: ProgressAggregator
    ) -> ScannedNodeData? {
        guard !Task.isCancelled else { return nil }
        guard !AppConfig.isProtectedPath(parentURL, homeDirectory: homeDirectory) else { return nil }
        guard FileManager.default.fileExists(atPath: parentURL.path) else { return nil }

        let versionFolders = DirectoryListing.children(
            of: parentURL,
            homeDirectory: homeDirectory,
            observer: aggregator
        )

        let defaultSelected = (safetyRating == .safeToRebuild)
        var children: [ScannedNodeData] = []

        for versionDir in versionFolders {
            if Task.isCancelled { return nil }
            let candidate = versionDir.appendingPathComponent(subpathComponent, isDirectory: true)
            guard FileManager.default.fileExists(atPath: candidate.path) else { continue }
            guard !AppConfig.isProtectedPath(candidate, homeDirectory: homeDirectory) else { continue }

            aggregator.emitPath(AppConfig.displayPath(for: candidate, homeDirectory: homeDirectory))
            let size = DirectorySizeCalculator.calculateSize(
                of: candidate,
                homeDirectory: homeDirectory,
                observer: aggregator
            )
            guard size > 0 else { continue }

            children.append(
                ScannedNodeData(
                    name: "\(versionDir.lastPathComponent) — \(subpathComponent)",
                    url: candidate,
                    sizeInBytes: size,
                    category: category,
                    safetyRating: safetyRating,
                    isSelected: defaultSelected,
                    detailNote: detailNote,
                    children: nil
                )
            )
        }

        guard !children.isEmpty else { return nil }
        children.sort { $0.sizeInBytes > $1.sizeInBytes }
        let total = children.reduce(0) { $0 + $1.sizeInBytes }

        return ScannedNodeData(
            name: name,
            url: parentURL,
            sizeInBytes: total,
            category: category,
            safetyRating: safetyRating,
            isSelected: defaultSelected,
            detailNote: detailNote,
            children: children
        )
    }

    private nonisolated static func scanUnavailableSimulators(
        homeDirectory: URL,
        cliRunner: CLIProcessRunner
    ) async -> ScannedNodeData? {
        guard !Task.isCancelled else { return nil }
        let unavailable = await cliRunner.listUnavailableXcodeSimulators(homeDirectory: homeDirectory)
        guard !unavailable.isEmpty else { return nil }

        let totalSize = unavailable.reduce(0) { $0 + $1.sizeInBytes }
        let devicesRoot = homeDirectory.appendingPathComponent("Library/Developer/CoreSimulator/Devices")
        let summaryNote = "\(unavailable.count) unavailable simulator\(unavailable.count == 1 ? "" : "s") • cleaned via xcrun simctl delete unavailable"

        return ScannedNodeData(
            name: "Unavailable Xcode Simulators",
            url: devicesRoot,
            sizeInBytes: max(totalSize, Int64(unavailable.count) * 1_024),
            category: .xcode,
            safetyRating: .safeToRebuild,
            isSelected: true,
            detailNote: summaryNote,
            cleaningAction: .deleteUnavailableSimulators,
            children: nil
        )
    }

    private nonisolated static func scanStaleDownloads(
        homeDirectory: URL,
        aggregator: ProgressAggregator
    ) -> ScannedNodeData? {
        guard !Task.isCancelled else { return nil }
        let downloadsURL = homeDirectory.appendingPathComponent("Downloads", isDirectory: true)
        guard FileManager.default.fileExists(atPath: downloadsURL.path) else { return nil }

        let now = Date()
        guard let cutoffDate = Calendar.current.date(
            byAdding: .day,
            value: -AppConfig.staleDownloadAgeDays,
            to: now
        ) else {
            return nil
        }

        let targetExtensions: Set<String> = ["dmg", "pkg", "iso", "zip"]
        let dateKeys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .creationDateKey,
            .contentModificationDateKey,
            .totalFileAllocatedSizeKey,
            .fileSizeKey
        ]

        // ~/Downloads is TCC-protected: a denial is reported (non-fatal) and the job simply yields nothing.
        let entries = DirectoryListing.children(
            of: downloadsURL,
            homeDirectory: homeDirectory,
            observer: aggregator
        )

        var staleItems: [ScannedNodeData] = []

        for fileURL in entries {
            if Task.isCancelled { return nil }
            guard targetExtensions.contains(fileURL.pathExtension.lowercased()) else { continue }
            if AppConfig.isProtectedPath(fileURL, homeDirectory: homeDirectory) { continue }

            guard let values = try? fileURL.resourceValues(forKeys: dateKeys),
                  values.isRegularFile == true else {
                continue
            }

            // The MOST RECENT of creation/modification date decides staleness (conservative).
            guard let itemDate = [values.creationDate, values.contentModificationDate]
                .compactMap({ $0 })
                .max(),
                itemDate < cutoffDate else {
                continue
            }

            let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            guard size > 0 else { continue }

            let ageDays = Calendar.current.dateComponents([.day], from: itemDate, to: now).day
                ?? AppConfig.staleDownloadAgeDays
            aggregator.emitPath(AppConfig.displayPath(for: fileURL, homeDirectory: homeDirectory))

            staleItems.append(
                ScannedNodeData(
                    name: fileURL.lastPathComponent,
                    url: fileURL,
                    sizeInBytes: size,
                    category: .staleDownloads,
                    safetyRating: .reviewRecommended,
                    isSelected: false,
                    detailNote: "Downloaded \(ageDays) days ago (.\(fileURL.pathExtension.lowercased()))",
                    children: nil
                )
            )
        }

        guard !staleItems.isEmpty else { return nil }
        staleItems.sort { $0.sizeInBytes > $1.sizeInBytes }
        let total = staleItems.reduce(0) { $0 + $1.sizeInBytes }

        return ScannedNodeData(
            name: "Old Installers & Archives (> \(AppConfig.staleDownloadAgeDays) days)",
            url: downloadsURL,
            sizeInBytes: total,
            category: .staleDownloads,
            safetyRating: .reviewRecommended,
            isSelected: false,
            detailNote: "Disk images, installers, and zip archives older than \(AppConfig.staleDownloadAgeDays) days",
            children: staleItems
        )
    }

    private nonisolated static func scanUnusedApps(
        homeDirectory: URL,
        spotlightService: SpotlightQueryService,
        aggregator: ProgressAggregator
    ) async -> ScannedNodeData? {
        guard !Task.isCancelled else { return nil }
        let candidates = await spotlightService.findUnusedApplications(
            thresholdDays: AppConfig.unusedAppAgeDays,
            homeDirectory: homeDirectory,
            observer: aggregator
        )

        guard !candidates.isEmpty else { return nil }

        let children = candidates.map { candidate in
            ScannedNodeData(
                name: candidate.name,
                url: candidate.url,
                sizeInBytes: candidate.sizeInBytes,
                category: .unusedApps,
                safetyRating: .reviewRecommended,
                isSelected: false,
                detailNote: candidate.detailDescription,
                children: nil
            )
        }

        let total = children.reduce(0) { $0 + $1.sizeInBytes }
        return ScannedNodeData(
            name: "Unopened Apps (> \(AppConfig.unusedAppAgeDays) days)",
            url: URL(fileURLWithPath: "/Applications", isDirectory: true),
            sizeInBytes: total,
            category: .unusedApps,
            safetyRating: .reviewRecommended,
            isSelected: false,
            detailNote: "Applications not launched in over \(AppConfig.unusedAppAgeDays) days via Spotlight",
            children: children
        )
    }

    // MARK: - Manual Scan Orchestration

    private func executeManualScan(
        directories: [URL],
        homeDirectory: URL,
        continuation: AsyncStream<ScanStreamEvent>.Continuation
    ) async {
        let validDirectories = directories.filter { url in
            !AppConfig.isProtectedPath(url, homeDirectory: homeDirectory)
        }

        guard !validDirectories.isEmpty else {
            continuation.yield(.completed([], .empty))
            continuation.finish()
            return
        }

        let aggregator = ProgressAggregator(totalJobs: validDirectories.count, continuation: continuation)
        var rootNodes: [ScannedNodeData] = []

        for directoryURL in validDirectories {
            if Task.isCancelled {
                continuation.yield(.cancelled)
                continuation.finish()
                return
            }

            let displayPath = AppConfig.displayPath(for: directoryURL, homeDirectory: homeDirectory)
            aggregator.emitPath(displayPath, force: true)

            // Crawl off the actor's executor so the actor stays responsive to cancellation.
            let scanned = await Task.detached(priority: .utility) {
                Self.scanManualDirectory(
                    directoryURL,
                    homeDirectory: homeDirectory,
                    aggregator: aggregator
                )
            }.value

            if let scanned {
                rootNodes.append(scanned)
                aggregator.recordJobCompletion(
                    path: displayPath,
                    addedItems: Self.countLeaves(scanned),
                    addedBytes: scanned.totalBytes
                )
            } else {
                aggregator.recordJobCompletion(path: displayPath, addedItems: 0, addedBytes: 0)
            }
        }

        if Task.isCancelled {
            continuation.yield(.cancelled)
            continuation.finish()
            return
        }

        rootNodes.sort { $0.totalBytes > $1.totalBytes }
        let totalBytes = rootNodes.reduce(0) { $0 + $1.totalBytes }
        let totalLeaves = rootNodes.reduce(0) { $0 + Self.countLeaves($1) }

        continuation.yield(
            .progress(
                path: "Manual scan complete",
                fraction: 1.0,
                itemsFound: totalLeaves,
                totalBytes: totalBytes
            )
        )
        continuation.yield(.completed(rootNodes, aggregator.reportSnapshot()))
        continuation.finish()
    }

    private nonisolated static func scanManualDirectory(
        _ directoryURL: URL,
        homeDirectory: URL,
        aggregator: ProgressAggregator
    ) -> ScannedNodeData? {
        guard !AppConfig.isProtectedPath(directoryURL, homeDirectory: homeDirectory) else {
            logger.notice("Skipped protected directory in manual scan: \(directoryURL.path, privacy: .public)")
            return nil
        }

        let entries = DirectoryListing.children(
            of: directoryURL,
            homeDirectory: homeDirectory,
            observer: aggregator
        )

        var children: [ScannedNodeData] = []
        for entryURL in entries {
            if Task.isCancelled { return nil }
            if AppConfig.isProtectedPath(entryURL, homeDirectory: homeDirectory) { continue }

            aggregator.emitPath(AppConfig.displayPath(for: entryURL, homeDirectory: homeDirectory))

            let size = DirectorySizeCalculator.calculateSize(
                of: entryURL,
                homeDirectory: homeDirectory,
                observer: aggregator
            )
            guard size > 0 else { continue }

            children.append(
                ScannedNodeData(
                    name: entryURL.lastPathComponent,
                    url: entryURL,
                    sizeInBytes: size,
                    category: .customFolder,
                    safetyRating: .caution,
                    isSelected: false,
                    detailNote: nil,
                    children: nil
                )
            )
        }

        guard !children.isEmpty else { return nil }
        children.sort { $0.sizeInBytes > $1.sizeInBytes }
        let totalSize = children.reduce(0) { $0 + $1.sizeInBytes }

        return ScannedNodeData(
            name: directoryURL.lastPathComponent,
            url: directoryURL,
            sizeInBytes: totalSize,
            category: .customFolder,
            safetyRating: .caution,
            isSelected: false,
            detailNote: AppConfig.displayPath(for: directoryURL, homeDirectory: homeDirectory),
            children: children
        )
    }

    // MARK: - Tree Grouping

    private nonisolated static func buildGroupedTree(
        from nodes: [ScannedNodeData],
        homeDirectory: URL
    ) -> [ScannedNodeData] {
        guard !nodes.isEmpty else { return [] }

        let groupedByRootTitle = Dictionary(grouping: nodes) { $0.category.rootGroupTitle }
        var rootGroups: [ScannedNodeData] = []

        for (groupTitle, items) in groupedByRootTitle {
            let sortedItems = items.sorted { $0.totalBytes > $1.totalBytes }
            guard let primaryCategory = sortedItems.first?.category else { continue }

            let totalSize = sortedItems.reduce(0) { $0 + $1.totalBytes }
            let worstSafety = sortedItems.map(\.safetyRating).max() ?? primaryCategory.defaultSafetyRating
            let allSelected = sortedItems.allSatisfy(\.isSelected)

            rootGroups.append(
                ScannedNodeData(
                    name: groupTitle,
                    url: homeDirectory,
                    sizeInBytes: totalSize,
                    category: primaryCategory,
                    safetyRating: worstSafety,
                    isSelected: allSelected,
                    detailNote: "\(sortedItems.count) cleanable location\(sortedItems.count == 1 ? "" : "s")",
                    children: sortedItems
                )
            )
        }

        return rootGroups.sorted { $0.totalBytes > $1.totalBytes }
    }

    private nonisolated static func countLeaves(_ node: ScannedNodeData) -> Int {
        if let children = node.children, !children.isEmpty {
            return children.reduce(0) { $0 + countLeaves($1) }
        }
        return 1
    }
}
