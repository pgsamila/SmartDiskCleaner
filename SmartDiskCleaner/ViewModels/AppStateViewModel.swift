//
//  AppStateViewModel.swift
//  SmartDiskCleaner
//

import AppKit
import Foundation
import Observation
import os

/// Active screen within SmartDiskCleaner's 6-screen navigation flow.
nonisolated enum AppScreen: Hashable, Sendable {
    case home
    case scanning
    case resultsTree
    case cleaning
    case summary
    case about
}

/// Remembers whether the current results came from a Quick Scan or Manual Scan so "Scan Again" works seamlessly.
nonisolated enum ScanOriginMode: Equatable, Sendable {
    case quick
    case manual([URL])
}

/// Single source of truth for application navigation, live scanning, selection state, and safe trashing.
@MainActor
@Observable
final class AppStateViewModel {
    // MARK: - Core Navigation & Scan State
    var currentScreen: AppScreen = .home
    var scannedTree: [CacheItemNode] = []
    var isScanning: Bool = false
    var currentScanningPath: String = ""
    var scanProgress: Double = 0
    var detectedItemCount: Int = 0
    var totalDetectedBytes: Int64 = 0
    var totalSelectedBytes: Int64 = 0
    var selectedItemCount: Int = 0
    var cleanedBytes: Int64 = 0
    var showDeleteConfirmationModal: Bool = false

    // MARK: - Cleaning State
    var isCleaning: Bool = false
    var cleanProgress: Double = 0
    var currentCleaningItemName: String = ""
    var currentCleaningPath: String = ""
    var completedCleaningCount: Int = 0
    var totalCleaningCount: Int = 0
    var lastCleanWasDryRun: Bool = AppConfig.isDryRunMode
    var cleanFailures: [TrashItemFailure] = []

    // MARK: - Auxiliary Modals & Settings
    var showManualScanPicker: Bool = false
    var showHelpSheet: Bool = false
    var showSettingsSheet: Bool = false
    var manualScanAlertMessage: String?
    var lastScanMode: ScanOriginMode = .quick

    // MARK: - Permissions, Reports & Notices
    /// Cached Full Disk Access status (refreshed off-main; views never perform I/O).
    var fullDiskAccessStatus: FullDiskAccessStatus = .unknown
    /// Folders skipped during the most recent scan because macOS denied access.
    var lastScanReport: ScanReport = .empty
    /// Non-intrusive status shown on Home (e.g., after a stopped scan).
    var homeNotice: String?
    /// Non-intrusive status shown on Results (e.g., after a cancelled clean).
    var resultsNotice: String?
    var cleanedItemCount: Int = 0
    var isCleanCancelRequested: Bool = false

    /// Mirrors `AppConfig.isDryRunMode` reactively for SwiftUI views and Settings controls.
    var isDryRunMode: Bool = AppConfig.isDryRunMode {
        didSet {
            AppConfig.isDryRunMode = isDryRunMode
        }
    }

    @ObservationIgnored
    private let scannerService: DirectoryScannerService

    @ObservationIgnored
    private let trashManagerService: TrashManagerService

    @ObservationIgnored
    private var activeScanTask: Task<Void, Never>?

    @ObservationIgnored
    private var activeCleanTask: Task<Void, Never>?

    /// Monotonic tokens so a late event or completion from a superseded scan/clean can never mutate state.
    @ObservationIgnored
    private var scanGeneration: Int = 0

    @ObservationIgnored
    private var cleanGeneration: Int = 0

    @ObservationIgnored
    private var cleanCancellation: CleanCancellationToken?

    @ObservationIgnored
    private static let logger = Logger(
        subsystem: AppConfig.bundleIdentifier,
        category: "AppStateViewModel"
    )

    init(
        scannerService: DirectoryScannerService = DirectoryScannerService(),
        trashManagerService: TrashManagerService = TrashManagerService()
    ) {
        self.scannerService = scannerService
        self.trashManagerService = trashManagerService
        self.isDryRunMode = AppConfig.isDryRunMode
    }

    // MARK: - Computed Helpers

    var formattedSelectedSize: String {
        ByteSizeFormatter.string(fromByteCount: totalSelectedBytes)
    }

    var formattedTotalDetectedSize: String {
        ByteSizeFormatter.string(fromByteCount: totalDetectedBytes)
    }

    var formattedCleanedSize: String {
        ByteSizeFormatter.string(fromByteCount: cleanedBytes)
    }

    var selectedLeafNodes: [CacheItemNode] {
        scannedTree.flatMap { $0.collectSelectedLeafNodes() }
    }

    var hasSelectedItems: Bool {
        selectedItemCount > 0
    }

    var hasSafeItemsSelectedOnly: Bool {
        let leaves = selectedLeafNodes
        return !leaves.isEmpty && leaves.allSatisfy { $0.safetyRating == .safeToRebuild }
    }

    /// `true` only when the FDA probe positively confirmed access (no I/O is performed here).
    var appearsToHaveFullDiskAccess: Bool {
        fullDiskAccessStatus == .granted
    }

    /// Probes Full Disk Access on a background thread and publishes the result on the main actor.
    func refreshFullDiskAccessStatus() async {
        let status = await Task.detached(priority: .utility) {
            PermissionService.currentFullDiskAccessStatus()
        }.value
        if status != fullDiskAccessStatus {
            fullDiskAccessStatus = status
        }
    }

    // MARK: - Scanning Actions

    func startQuickScan() {
        cancelRunningTasks()

        lastScanMode = .quick
        resetScanMetrics()
        isScanning = true
        currentScreen = .scanning

        let generation = scanGeneration
        let stream = scannerService.startQuickScan()
        activeScanTask = Task { [weak self] in
            guard let self else { return }
            await self.consumeScanStream(stream, generation: generation)
        }
        Task { await refreshFullDiskAccessStatus() }
    }

    func startManualScan(directories: [URL]) {
        let protectedURLs = directories.filter { AppConfig.isProtectedPath($0) }
        let allowedURLs = directories.filter { !AppConfig.isProtectedPath($0) }

        if !protectedURLs.isEmpty && allowedURLs.isEmpty {
            manualScanAlertMessage = "The selected folder is protected by SmartDisk Cleaner's credential & session safety guard and cannot be scanned."
            return
        }

        if !protectedURLs.isEmpty {
            manualScanAlertMessage = "Skipped \(protectedURLs.count) protected folder(s) containing credentials, browser sessions, or system state."
        } else {
            manualScanAlertMessage = nil
        }

        guard !allowedURLs.isEmpty else { return }

        cancelRunningTasks()
        showManualScanPicker = false

        lastScanMode = .manual(allowedURLs)
        resetScanMetrics()
        isScanning = true
        currentScreen = .scanning

        let generation = scanGeneration
        let stream = scannerService.startManualScan(directories: allowedURLs)
        activeScanTask = Task { [weak self] in
            guard let self else { return }
            await self.consumeScanStream(stream, generation: generation)
        }
        Task { await refreshFullDiskAccessStatus() }
    }

    func scanAgain() {
        switch lastScanMode {
        case .quick:
            startQuickScan()
        case .manual(let urls):
            startManualScan(directories: urls)
        }
    }

    func stopScan() {
        scanGeneration &+= 1 // any in-flight event from this scan is now ignored
        activeScanTask?.cancel()
        activeScanTask = nil
        isScanning = false
        scanProgress = 0
        currentScanningPath = ""
        homeNotice = "Scan stopped before completion — no files were changed."
        currentScreen = .home
    }

    private func consumeScanStream(_ stream: AsyncStream<ScanStreamEvent>, generation: Int) async {
        for await event in stream {
            // Drop events from a superseded/stopped scan (prevents stale UI mutation).
            guard generation == scanGeneration, !Task.isCancelled else { return }

            switch event {
            case .progress(let path, let fraction, let itemsFound, let totalBytes):
                currentScanningPath = path
                scanProgress = fraction
                detectedItemCount = itemsFound
                totalDetectedBytes = totalBytes

            case .completed(let snapshots, let report):
                // Defense in depth: a protected leaf can never reach the tree, let alone be selected.
                let sanitized = snapshots.compactMap { Self.sanitize($0) }
                scannedTree = sanitized.map { CacheItemNode(from: $0) }
                lastScanReport = report
                resultsNotice = nil
                isScanning = false
                scanProgress = 1.0
                recalculateTotals()
                currentScreen = .resultsTree

            case .cancelled:
                isScanning = false
                homeNotice = "Scan stopped before completion — no files were changed."
                currentScreen = .home
            }
        }

        // Stream ended without a terminal event: never leave the UI stuck on the scanning screen.
        guard generation == scanGeneration else { return }
        if isScanning {
            isScanning = false
            homeNotice = "Scan ended unexpectedly — no files were changed."
            currentScreen = .home
        }
        activeScanTask = nil
    }

    /// Removes protected leaves and empty containers; recomputes container sizes/selection from survivors.
    private static func sanitize(_ node: ScannedNodeData) -> ScannedNodeData? {
        if let children = node.children {
            let kept = children.compactMap { sanitize($0) }
            guard !kept.isEmpty else { return nil }
            return ScannedNodeData(
                id: node.id,
                name: node.name,
                url: node.url,
                sizeInBytes: kept.reduce(0) { $0 + $1.totalBytes },
                category: node.category,
                safetyRating: node.safetyRating,
                isSelected: kept.allSatisfy(\.isSelected),
                detailNote: node.detailNote,
                cleaningAction: node.cleaningAction,
                children: kept
            )
        }

        if node.cleaningAction == .trashFile, AppConfig.isProtectedForDeletion(node.url) {
            logger.error("Dropped protected item from results: \(node.url.path, privacy: .public)")
            return nil
        }
        return node
    }

    // MARK: - Tree Selection Actions

    func toggleSelection(for node: CacheItemNode) {
        node.toggleSelection()
        recalculateTotals()
    }

    func selectAllSafe() {
        for root in scannedTree {
            root.selectOnlySafeRecursively()
        }
        recalculateTotals()
    }

    func selectAll() {
        for root in scannedTree {
            root.setSelectedRecursively(true)
        }
        recalculateTotals()
    }

    func deselectAll() {
        for root in scannedTree {
            root.setSelectedRecursively(false)
        }
        recalculateTotals()
    }

    func recalculateTotals() {
        totalDetectedBytes = scannedTree.reduce(0) { $0 + $1.recursiveSizeInBytes }
        totalSelectedBytes = scannedTree.reduce(0) { $0 + $1.recursiveSelectedBytes }
        detectedItemCount = scannedTree.reduce(0) { $0 + $1.leafCount }
        selectedItemCount = scannedTree.reduce(0) { $0 + $1.selectedLeafCount }
    }

    // MARK: - Cleaning Actions

    func requestMoveToTrash() {
        recalculateTotals()
        guard hasSelectedItems else { return }
        showDeleteConfirmationModal = true
    }

    func confirmMoveToTrash() {
        showDeleteConfirmationModal = false
        guard !isCleaning else { return }

        let leafTargets = selectedLeafNodes.map { $0.makeTrashTarget() }
        guard !leafTargets.isEmpty else { return }

        activeCleanTask?.cancel()
        cleanGeneration &+= 1
        let generation = cleanGeneration
        let token = CleanCancellationToken()
        cleanCancellation = token

        isCleaning = true
        isCleanCancelRequested = false
        resultsNotice = nil
        cleanProgress = 0
        cleanedBytes = 0
        cleanedItemCount = 0
        completedCleaningCount = 0
        totalCleaningCount = leafTargets.count
        currentCleaningItemName = leafTargets.first?.name ?? ""
        currentCleaningPath = leafTargets.first.map { AppConfig.displayPath(for: $0.url) } ?? ""
        cleanFailures = []
        lastCleanWasDryRun = AppConfig.isDryRunMode
        currentScreen = .cleaning

        let stream = trashManagerService.cleanTargets(leafTargets, cancellation: token)
        activeCleanTask = Task { [weak self] in
            guard let self else { return }
            await self.consumeCleanStream(stream, generation: generation)
        }
    }

    /// Requests a graceful stop BETWEEN items. The stream consumer is deliberately NOT cancelled, so the
    /// service's final `.finished` event (with everything already processed) is always delivered.
    func cancelCleaning() {
        guard isCleaning else { return }
        isCleanCancelRequested = true
        cleanCancellation?.cancel()
    }

    private func consumeCleanStream(_ stream: AsyncStream<CleanStreamEvent>, generation: Int) async {
        for await event in stream {
            guard generation == cleanGeneration else { return }

            switch event {
            case .progress(let itemName, let path, let completed, let total, let bytesSoFar):
                currentCleaningItemName = itemName
                currentCleaningPath = path
                completedCleaningCount = completed
                totalCleaningCount = total
                cleanedBytes = bytesSoFar
                cleanProgress = total > 0 ? Double(completed) / Double(total) : 0

            case .finished(let summary):
                finishCleaning(with: summary)
            }
        }

        // Stream ended without `.finished` (should be impossible): recover instead of hanging.
        guard generation == cleanGeneration else { return }
        if isCleaning {
            isCleaning = false
            resultsNotice = "Cleaning ended unexpectedly. Some items may not have been moved."
            currentScreen = .resultsTree
        }
        activeCleanTask = nil
    }

    private func finishCleaning(with summary: CleanSummaryResult) {
        isCleaning = false
        isCleanCancelRequested = false
        cleanedBytes = summary.cleanedBytes
        cleanedItemCount = summary.cleanedItemIDs.count
        lastCleanWasDryRun = summary.wasDryRun
        cleanFailures = summary.failures

        let removedSet = Set(summary.cleanedItemIDs)
        if !removedSet.isEmpty {
            scannedTree.removeAll { $0.pruneNodes(matching: removedSet) }
            recalculateTotals()
        }

        if summary.wasCancelled {
            let freed = ByteSizeFormatter.string(fromByteCount: summary.cleanedBytes)
            resultsNotice = summary.cleanedItemIDs.isEmpty
                ? "Cleaning cancelled — nothing was moved."
                : "Cleaning cancelled — \(summary.cleanedItemIDs.count) item(s) (\(freed)) were \(summary.wasDryRun ? "simulated" : "moved to the Bin") before stopping."
            currentScreen = .resultsTree
        } else {
            cleanProgress = 1.0
            currentScreen = .summary
        }
        activeCleanTask = nil
    }

    // MARK: - Navigation & System Actions

    func returnToHome() {
        cancelRunningTasks()
        showDeleteConfirmationModal = false
        currentScreen = .home
    }

    func openAbout() {
        currentScreen = .about
    }

    func openMacOSBin() {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        NSWorkspace.shared.open(trashURL)
    }

    func revealInFinder(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openFullDiskAccessSettings() {
        if let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(settingsURL)
        }
    }

    func quitApplication() {
        NSApplication.shared.terminate(nil)
    }

    private func resetScanMetrics() {
        scannedTree = []
        lastScanReport = .empty
        homeNotice = nil
        resultsNotice = nil
        cleanedItemCount = 0
        currentScanningPath = "Initializing scanner…"
        scanProgress = 0
        detectedItemCount = 0
        totalDetectedBytes = 0
        totalSelectedBytes = 0
        selectedItemCount = 0
        cleanedBytes = 0
        cleanFailures = []
    }

    private func cancelRunningTasks() {
        scanGeneration &+= 1
        cleanGeneration &+= 1
        cleanCancellation?.cancel()
        cleanCancellation = nil
        isCleanCancelRequested = false
        activeScanTask?.cancel()
        activeScanTask = nil
        activeCleanTask?.cancel()
        activeCleanTask = nil
        isScanning = false
        isCleaning = false
    }

    // MARK: - Non-Destructive Preview Fixture

    static func previewFixture(screen: AppScreen = .resultsTree) -> AppStateViewModel {
        let vm = AppStateViewModel()
        vm.currentScreen = screen

        let derived1 = CacheItemNode(
            name: "SmartDiskCleaner-bhx29k",
            url: URL(fileURLWithPath: "/tmp/SmartDiskCleanerPreview/DerivedData/SmartDiskCleaner"),
            sizeInBytes: 24_800_000_000,
            category: .xcode,
            safetyRating: .safeToRebuild,
            isSelected: true
        )
        let derived2 = CacheItemNode(
            name: "PocketNotes-m84a1q",
            url: URL(fileURLWithPath: "/tmp/SmartDiskCleanerPreview/DerivedData/PocketNotes"),
            sizeInBytes: 18_400_000_000,
            category: .xcode,
            safetyRating: .safeToRebuild,
            isSelected: true
        )
        let xcodeGroup = CacheItemNode(
            name: "Xcode DerivedData",
            url: URL(fileURLWithPath: "/tmp/SmartDiskCleanerPreview/DerivedData"),
            sizeInBytes: 43_200_000_000,
            category: .xcode,
            safetyRating: .safeToRebuild,
            isSelected: true,
            detailNote: "Intermediate build artifacts and indexes",
            children: [derived1, derived2]
        )
        let npmNode = CacheItemNode(
            name: "npm Cache",
            url: URL(fileURLWithPath: "/tmp/SmartDiskCleanerPreview/npm"),
            sizeInBytes: 5_000_000_000,
            category: .packageManagers,
            safetyRating: .safeToRebuild,
            isSelected: true,
            detailNote: "Content-addressable npm package cache"
        )
        let devRoot = CacheItemNode(
            name: "Developer Environments",
            url: URL(fileURLWithPath: "/tmp/SmartDiskCleanerPreview"),
            sizeInBytes: 48_200_000_000,
            category: .xcode,
            safetyRating: .safeToRebuild,
            isSelected: true,
            children: [xcodeGroup, npmNode]
        )

        let creativeLeaf = CacheItemNode(
            name: "Adobe Premiere / AE Media Cache",
            url: URL(fileURLWithPath: "/tmp/SmartDiskCleanerPreview/Adobe"),
            sizeInBytes: 18_200_000_000,
            category: .creativeTools,
            safetyRating: .safeToRebuild,
            isSelected: false
        )
        let creativeRoot = CacheItemNode(
            name: "Creative Tools & Game Engines",
            url: URL(fileURLWithPath: "/tmp/SmartDiskCleanerPreview/Creative"),
            sizeInBytes: 18_200_000_000,
            category: .creativeTools,
            safetyRating: .safeToRebuild,
            isSelected: false,
            children: [creativeLeaf]
        )

        vm.scannedTree = [devRoot, creativeRoot]
        vm.recalculateTotals()
        vm.cleanedBytes = 48_200_000_000
        vm.scanProgress = 0.64
        vm.currentScanningPath = "~/Library/Developer/Xcode/DerivedData/SmartDiskCleaner/Build/Intermediates.noindex"
        vm.cleanProgress = 0.55
        vm.currentCleaningItemName = "SmartDiskCleaner-bhx29k"
        vm.currentCleaningPath = "~/Library/Developer/Xcode/DerivedData/SmartDiskCleaner-bhx29k"
        vm.completedCleaningCount = 5
        vm.totalCleaningCount = 9
        return vm
    }
}
