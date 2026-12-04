//
//  SpotlightQueryService.swift
//  SmartDiskCleaner
//

import CoreServices
import Foundation
import os

/// Represents an application bundle that has not been opened within the configured threshold.
nonisolated struct UnusedAppCandidate: Identifiable, Sendable {
    let id: UUID
    let name: String
    let url: URL
    let sizeInBytes: Int64
    let lastUsedDate: Date?
    let daysUnused: Int

    init(
        id: UUID = UUID(),
        name: String,
        url: URL,
        sizeInBytes: Int64,
        lastUsedDate: Date?,
        daysUnused: Int
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.sizeInBytes = sizeInBytes
        self.lastUsedDate = lastUsedDate
        self.daysUnused = daysUnused
    }

    var detailDescription: String {
        if let lastUsedDate {
            let formatted = DateFormatter.localizedString(
                from: lastUsedDate,
                dateStyle: .medium,
                timeStyle: .none
            )
            return "Last opened \(daysUnused) days ago (\(formatted))"
        }
        return "Never opened • installed \(daysUnused)+ days ago"
    }
}

/// Queries Spotlight metadata (`kMDItemLastUsedDate` via `MDItemCreateWithURL`) to identify unused apps.
/// Application bundles are always treated as single units (sized via Spotlight or one package-unit crawl).
actor SpotlightQueryService {
    private static let logger = Logger(
        subsystem: AppConfig.bundleIdentifier,
        category: "SpotlightQueryService"
    )

    /// Scans `/Applications` and `~/Applications` for `.app` bundles unopened in more than `thresholdDays`.
    func findUnusedApplications(
        thresholdDays: Int = AppConfig.unusedAppAgeDays,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        observer: CrawlObserving? = nil
    ) async -> [UnusedAppCandidate] {
        let now = Date()
        guard let cutoffDate = Calendar.current.date(byAdding: .day, value: -thresholdDays, to: now) else {
            return []
        }

        let searchRoots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            homeDirectory.appendingPathComponent("Applications", isDirectory: true)
        ]

        let currentAppPath = Bundle.main.bundleURL.standardizedFileURL.path.lowercased()
        var candidates: [UnusedAppCandidate] = []
        var visitedPaths = Set<String>()

        for root in searchRoots {
            if Task.isCancelled { break }
            guard FileManager.default.fileExists(atPath: root.path) else { continue }

            // Top level only: `.app` bundles are never descended into when listing.
            let entries = DirectoryListing.children(
                of: root,
                homeDirectory: homeDirectory,
                observer: observer
            )

            for appURL in entries {
                if Task.isCancelled { break }
                guard appURL.pathExtension.lowercased() == "app" else { continue }

                let standardized = appURL.standardizedFileURL.path.lowercased()
                guard visitedPaths.insert(standardized).inserted else { continue }
                if standardized == currentAppPath { continue }

                let candidate = autoreleasepool {
                    Self.evaluate(
                        appURL: appURL,
                        cutoffDate: cutoffDate,
                        now: now,
                        thresholdDays: thresholdDays,
                        homeDirectory: homeDirectory,
                        observer: observer
                    )
                }
                if let candidate { candidates.append(candidate) }
            }
        }

        return candidates.sorted { $0.sizeInBytes > $1.sizeInBytes }
    }

    private static func evaluate(
        appURL: URL,
        cutoffDate: Date,
        now: Date,
        thresholdDays: Int,
        homeDirectory: URL,
        observer: CrawlObserving?
    ) -> UnusedAppCandidate? {
        // Never suggest protected paths or apps that resolve into the sealed system volume.
        if AppConfig.isProtectedPath(appURL, homeDirectory: homeDirectory) { return nil }
        if appURL.resolvingSymlinksInPath().path.hasPrefix("/System/") { return nil }

        observer?.crawlDidVisit(path: AppConfig.displayPath(for: appURL, homeDirectory: homeDirectory))

        let metadata = readSpotlightUsageMetadata(for: appURL)
        let referenceDate: Date?
        let wasEverOpened: Bool

        if let lastUsed = metadata.lastUsedDate {
            referenceDate = lastUsed
            wasEverOpened = true
        } else {
            // Only flag never-opened apps if they were installed before the cutoff date.
            referenceDate = metadata.dateAdded ?? creationDate(for: appURL)
            wasEverOpened = false
        }

        guard let referenceDate, referenceDate < cutoffDate else { return nil }

        let days = max(
            thresholdDays,
            Calendar.current.dateComponents([.day], from: referenceDate, to: now).day ?? thresholdDays
        )

        let bundleSize: Int64
        if let spotlightSize = metadata.physicalSize, spotlightSize > 0 {
            bundleSize = spotlightSize
        } else {
            bundleSize = DirectorySizeCalculator.calculateSize(
                of: appURL,
                homeDirectory: homeDirectory,
                observer: observer
            )
        }
        guard bundleSize > 0 else { return nil }

        return UnusedAppCandidate(
            name: appURL.deletingPathExtension().lastPathComponent,
            url: appURL,
            sizeInBytes: bundleSize,
            lastUsedDate: wasEverOpened ? referenceDate : nil,
            daysUnused: days
        )
    }

    private static func readSpotlightUsageMetadata(
        for url: URL
    ) -> (lastUsedDate: Date?, dateAdded: Date?, physicalSize: Int64?) {
        guard let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else {
            return (nil, nil, nil)
        }

        let lastUsedDate = MDItemCopyAttribute(mdItem, kMDItemLastUsedDate) as? Date
        let dateAdded = MDItemCopyAttribute(mdItem, kMDItemDateAdded) as? Date

        let physicalRaw = MDItemCopyAttribute(mdItem, "kMDItemPhysicalSize" as CFString)
            ?? MDItemCopyAttribute(mdItem, kMDItemFSSize)
        let physicalSize = (physicalRaw as? NSNumber)?.int64Value

        return (lastUsedDate, dateAdded, physicalSize)
    }

    private static func creationDate(for url: URL) -> Date? {
        let values = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
        return values?.addedToDirectoryDate ?? values?.creationDate
    }
}
