//
//  FileSystemCrawler.swift
//  SmartDiskCleaner
//
//  Shared, nonisolated filesystem traversal primitives:
//  - Streaming `FileManager.DirectoryEnumerator` crawling with error handlers (TCC-aware)
//  - `autoreleasepool` batching to bound memory on 8/16 GB machines
//  - Package/bundle (`.app`, `.framework`, `.bundle`, …) treated as single units
//  - Protected-content inspection used before trashing user-chosen folders
//

import Foundation
import os

// MARK: - Permission Errors (TCC / Full Disk Access)

/// Classifies Foundation / POSIX errors raised when macOS TCC or file permissions block access.
nonisolated enum PermissionErrorClassifier {
    static func isPermissionDenied(_ error: Error) -> Bool {
        let nsError = error as NSError

        if nsError.domain == NSCocoaErrorDomain {
            let code = nsError.code
            if code == CocoaError.Code.fileReadNoPermission.rawValue
                || code == CocoaError.Code.fileWriteNoPermission.rawValue {
                return true
            }
        }

        if nsError.domain == NSPOSIXErrorDomain {
            let code = nsError.code
            if code == Int(EPERM) || code == Int(EACCES) {
                return true
            }
        }

        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isPermissionDenied(underlying)
        }
        return false
    }
}

// MARK: - Crawl Observation & Reporting

/// Receives live crawl progress and permission-skip notifications from any thread.
nonisolated protocol CrawlObserving: Sendable {
    func crawlDidVisit(path: String)
    func crawlDidSkipRestricted(path: String)
}

/// Summary of folders skipped because macOS denied access (typically missing Full Disk Access).
nonisolated struct ScanReport: Sendable {
    let restrictedPathCount: Int
    let restrictedPathSamples: [String]

    static let empty = ScanReport(restrictedPathCount: 0, restrictedPathSamples: [])

    var hasRestrictedPaths: Bool { restrictedPathCount > 0 }
}

// MARK: - Streaming Directory Listing

nonisolated enum DirectoryListing {
    private static let batchSize = 512

    /// Streams the immediate children of `directory` through a `DirectoryEnumerator`
    /// (never loading the full tree), draining autoreleased Foundation objects every batch.
    /// Permission failures are reported to `observer` and skipped — they never throw or hang.
    static func children(
        of directory: URL,
        options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        observer: CrawlObserving? = nil
    ) -> [URL] {
        let errorHandler: (URL, Error) -> Bool = { failedURL, error in
            if PermissionErrorClassifier.isPermissionDenied(error) {
                observer?.crawlDidSkipRestricted(
                    path: AppConfig.displayPath(for: failedURL, homeDirectory: homeDirectory)
                )
            }
            return true // always continue; never abort a scan because one folder failed
        }

        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: DirectorySizeCalculator.crawlKeys,
            options: options.union(.skipsSubdirectoryDescendants),
            errorHandler: errorHandler
        ) else {
            return []
        }

        var results: [URL] = []
        var finished = false

        while !finished {
            autoreleasepool {
                if Task.isCancelled {
                    finished = true
                    return
                }
                for _ in 0..<batchSize {
                    guard let url = enumerator.nextObject() as? URL else {
                        finished = true
                        return
                    }
                    results.append(url)
                }
            }
        }
        return results
    }
}

// MARK: - Disk Usage Calculation

/// Measures real allocated disk usage using a streaming enumerator. Never follows symlinks,
/// never descends into protected paths, and treats packages as single sized units.
nonisolated enum DirectorySizeCalculator {
    static let crawlKeys: [URLResourceKey] = [
        .isDirectoryKey,
        .isRegularFileKey,
        .isSymbolicLinkKey,
        .isPackageKey,
        .fileSizeKey,
        .fileAllocatedSizeKey,
        .totalFileAllocatedSizeKey
    ]

    private static let crawlKeySet = Set(crawlKeys)
    private static let batchSize = 256

    static func calculateSize(
        of url: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        observer: CrawlObserving? = nil
    ) -> Int64 {
        guard !AppConfig.isProtectedPath(url, homeDirectory: homeDirectory) else {
            return 0
        }

        let rootValues: URLResourceValues
        do {
            rootValues = try url.resourceValues(forKeys: crawlKeySet)
        } catch {
            if PermissionErrorClassifier.isPermissionDenied(error) {
                observer?.crawlDidSkipRestricted(
                    path: AppConfig.displayPath(for: url, homeDirectory: homeDirectory)
                )
            }
            return 0
        }

        if rootValues.isSymbolicLink == true { return 0 }
        if rootValues.isRegularFile == true { return allocatedSize(from: rootValues) }
        guard rootValues.isDirectory == true else { return 0 }

        // `.app`, `.framework`, `.bundle`… are measured as one unit without per-item guard overhead.
        if rootValues.isPackage == true {
            return accumulate(
                root: url,
                enforceGuards: false,
                homeDirectory: homeDirectory,
                relevantProtected: [],
                observer: observer
            )
        }

        let relevantProtected = AppConfig.relevantProtectedSubpaths(under: url, homeDirectory: homeDirectory)
        return accumulate(
            root: url,
            enforceGuards: true,
            homeDirectory: homeDirectory,
            relevantProtected: relevantProtected,
            observer: observer
        )
    }

    private static func accumulate(
        root: URL,
        enforceGuards: Bool,
        homeDirectory: URL,
        relevantProtected: [String],
        observer: CrawlObserving?
    ) -> Int64 {
        let errorHandler: (URL, Error) -> Bool = { failedURL, error in
            if PermissionErrorClassifier.isPermissionDenied(error) {
                observer?.crawlDidSkipRestricted(
                    path: AppConfig.displayPath(for: failedURL, homeDirectory: homeDirectory)
                )
            }
            return true
        }

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: crawlKeys,
            options: [],
            errorHandler: errorHandler
        ) else {
            return 0
        }

        var total: Int64 = 0
        var finished = false

        while !finished {
            // Drain autoreleased URL / resource-value objects every batch (M1 8 GB friendly).
            autoreleasepool {
                if Task.isCancelled {
                    finished = true
                    return
                }

                for _ in 0..<batchSize {
                    guard let itemURL = enumerator.nextObject() as? URL else {
                        finished = true
                        return
                    }
                    guard let values = try? itemURL.resourceValues(forKeys: crawlKeySet) else {
                        continue
                    }

                    let isDirectory = values.isDirectory == true

                    // Never follow symlinks (prevents escaping into protected locations / loops).
                    if values.isSymbolicLink == true {
                        if isDirectory { enumerator.skipDescendants() }
                        continue
                    }

                    if enforceGuards {
                        let name = itemURL.lastPathComponent
                        let isProtected = AppConfig.isProtectedNameComponent(name)
                            || (!relevantProtected.isEmpty
                                && AppConfig.matchesAnyProtectedPath(
                                    rawPath: itemURL.path,
                                    protectedPaths: relevantProtected
                                ))
                        if isProtected {
                            if isDirectory { enumerator.skipDescendants() }
                            continue
                        }

                        // Nested bundles are sized as a single unit.
                        if isDirectory, values.isPackage == true {
                            total += accumulate(
                                root: itemURL,
                                enforceGuards: false,
                                homeDirectory: homeDirectory,
                                relevantProtected: [],
                                observer: observer
                            )
                            enumerator.skipDescendants()
                            continue
                        }
                    }

                    if values.isRegularFile == true {
                        total += allocatedSize(from: values)
                    }
                }

                if enforceGuards {
                    observer?.crawlDidVisit(
                        path: AppConfig.displayPath(for: root, homeDirectory: homeDirectory)
                    )
                }
            }
        }

        return total
    }

    private static func allocatedSize(from values: URLResourceValues) -> Int64 {
        if let allocated = values.totalFileAllocatedSize { return Int64(allocated) }
        if let allocated = values.fileAllocatedSize { return Int64(allocated) }
        if let logical = values.fileSize { return Int64(logical) }
        return 0
    }
}

// MARK: - Protected Content Inspection (pre-trash deep check)

nonisolated enum ProtectedContentVerdict: Sendable, Equatable {
    case clean
    case containsProtected(String)
    case unverifiable
    case cancelled
}

/// Verifies that a user-chosen directory does not CONTAIN credential/session data before it is trashed
/// as a whole (the size scan skips such content, so the displayed size would otherwise be misleading).
nonisolated enum ProtectedContentInspector {
    private static let inspectKeys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
    private static let inspectKeySet = Set(inspectKeys)
    private static let batchSize = 256

    static func inspect(
        root: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> ProtectedContentVerdict {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return .clean // files are fully covered by the path-level guard
        }

        let relevant = AppConfig.relevantProtectedSubpaths(under: root, homeDirectory: homeDirectory)
        var hadPermissionError = false
        let errorHandler: (URL, Error) -> Bool = { _, error in
            if PermissionErrorClassifier.isPermissionDenied(error) {
                hadPermissionError = true
            }
            return true
        }

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: inspectKeys,
            options: [],
            errorHandler: errorHandler
        ) else {
            return .unverifiable
        }

        var finished = false
        var cancelled = false
        var offendingPath: String?

        while !finished {
            autoreleasepool {
                if Task.isCancelled {
                    cancelled = true
                    finished = true
                    return
                }

                for _ in 0..<batchSize {
                    guard let itemURL = enumerator.nextObject() as? URL else {
                        finished = true
                        return
                    }

                    let values = try? itemURL.resourceValues(forKeys: inspectKeySet)
                    let isDirectory = values?.isDirectory == true

                    if values?.isSymbolicLink == true {
                        if isDirectory { enumerator.skipDescendants() }
                        continue
                    }

                    if AppConfig.isProtectedNameComponent(itemURL.lastPathComponent)
                        || (!relevant.isEmpty
                            && AppConfig.matchesAnyProtectedPath(rawPath: itemURL.path, protectedPaths: relevant)) {
                        offendingPath = AppConfig.displayPath(for: itemURL, homeDirectory: homeDirectory)
                        finished = true
                        return
                    }

                    if isDirectory, values?.isPackage == true {
                        enumerator.skipDescendants()
                    }
                }
            }
        }

        if cancelled { return .cancelled }
        if let offendingPath { return .containsProtected(offendingPath) }
        if hadPermissionError { return .unverifiable }
        return .clean
    }
}
