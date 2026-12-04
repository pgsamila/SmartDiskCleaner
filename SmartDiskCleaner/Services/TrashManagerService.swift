//
//  TrashManagerService.swift
//  SmartDiskCleaner
//

import Foundation
import os

/// Per-item failure record returned when an item cannot be moved to the macOS Bin.
nonisolated struct TrashItemFailure: Identifiable, Sendable {
    let id: UUID
    let itemName: String
    let path: String
    let reason: String

    init(id: UUID = UUID(), itemName: String, path: String, reason: String) {
        self.id = id
        self.itemName = itemName
        self.path = path
        self.reason = reason
    }
}

/// Final summary produced when a cleaning run completes or is gracefully cancelled.
nonisolated struct CleanSummaryResult: Sendable {
    let cleanedBytes: Int64
    let cleanedItemIDs: [UUID]
    let failures: [TrashItemFailure]
    let wasDryRun: Bool
    let wasCancelled: Bool
}

/// Real-time events emitted while `TrashManagerService` processes selected items.
nonisolated enum CleanStreamEvent: Sendable {
    case progress(
        currentItemName: String,
        currentPath: String,
        completedCount: Int,
        totalCount: Int,
        cleanedBytesSoFar: Int64
    )
    case finished(CleanSummaryResult)
}

/// Thread-safe cancellation flag. Cancelling the cleaning run through this token (instead of cancelling the
/// stream *consumer*) guarantees the final `.finished` event is still delivered, so the UI can never hang.
nonisolated final class CleanCancellationToken: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    init() {}

    var isCancelled: Bool { state.withLock { $0 } }

    func cancel() { state.withLock { $0 = true } }
}

/// Safe removal service that EXCLUSIVELY uses `FileManager.default.trashItem(at:resultingItemURL:)`
/// (or `xcrun simctl delete unavailable` for unavailable simulators) and honors `AppConfig.isDryRunMode`.
actor TrashManagerService {
    private static let logger = Logger(
        subsystem: AppConfig.bundleIdentifier,
        category: "TrashManagerService"
    )

    private enum TrashOutcome {
        case moved
        case simulated
        case alreadyAbsent
    }

    private let cliRunner = CLIProcessRunner()

    /// Streams safe trash execution for all supplied leaf targets.
    /// Supports clean cancellation between items so no filesystem call is left half-finished.
    nonisolated func cleanTargets(
        _ targets: [TrashTargetItem],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        cancellation: CleanCancellationToken = CleanCancellationToken()
    ) -> AsyncStream<CleanStreamEvent> {
        AsyncStream(CleanStreamEvent.self, bufferingPolicy: .bufferingNewest(128)) { continuation in
            let task = Task(priority: .userInitiated) { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                await self.executeClean(
                    targets: targets,
                    homeDirectory: homeDirectory,
                    cancellation: cancellation,
                    continuation: continuation
                )
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// Async helper for callers or tests wanting the summary directly.
    func moveTargetsToTrash(
        _ targets: [TrashTargetItem],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        cancellation: CleanCancellationToken = CleanCancellationToken()
    ) async -> CleanSummaryResult {
        var finalSummary = CleanSummaryResult(
            cleanedBytes: 0,
            cleanedItemIDs: [],
            failures: [],
            wasDryRun: AppConfig.isDryRunMode,
            wasCancelled: false
        )

        for await event in cleanTargets(targets, homeDirectory: homeDirectory, cancellation: cancellation) {
            if case .finished(let summary) = event {
                finalSummary = summary
            }
        }
        return finalSummary
    }

    private func executeClean(
        targets: [TrashTargetItem],
        homeDirectory: URL,
        cancellation: CleanCancellationToken,
        continuation: AsyncStream<CleanStreamEvent>.Continuation
    ) async {
        let startedAsDryRun = AppConfig.isDryRunMode
        let totalCount = targets.count
        var cleanedBytes: Int64 = 0
        var cleanedIDs: [UUID] = []
        var failures: [TrashItemFailure] = []
        var completedCount = 0
        var wasCancelled = false
        var performedRealOperation = false
        var simulatedCount = 0
        var simulatedBytes: Int64 = 0

        if startedAsDryRun {
            Self.logDryRun("=== DRY RUN STARTED: \(totalCount) item(s) selected — NO filesystem modifications will be performed ===")
        }

        func cancelRequested() -> Bool {
            Task.isCancelled || cancellation.isCancelled
        }

        func emitProgress(name: String, path: String) {
            continuation.yield(
                .progress(
                    currentItemName: name,
                    currentPath: path,
                    completedCount: completedCount,
                    totalCount: max(1, totalCount),
                    cleanedBytesSoFar: cleanedBytes
                )
            )
        }

        func recordFailure(_ target: TrashTargetItem, path: String, reason: String) {
            Self.logger.error("Refused/failed \(path, privacy: .public): \(reason, privacy: .public)")
            if startedAsDryRun || AppConfig.isDryRunMode {
                Self.logDryRun("BLOCKED \(path) — \(reason)")
            }
            failures.append(TrashItemFailure(itemName: target.name, path: path, reason: reason))
            completedCount += 1
            emitProgress(name: target.name, path: path)
        }

        for (index, target) in targets.enumerated() {
            if cancelRequested() {
                wasCancelled = true
                break
            }

            let displayPath = target.cleaningAction == .deleteUnavailableSimulators
                ? "xcrun simctl delete unavailable"
                : AppConfig.displayPath(for: target.url, homeDirectory: homeDirectory)

            emitProgress(name: target.name, path: displayPath)

            if target.cleaningAction == .trashFile {
                // Guard 1 — path-level, symlink-resolving, un-bypassable blacklist (re-evaluated at trash time).
                if let violation = Self.safetyViolation(for: target, homeDirectory: homeDirectory) {
                    recordFailure(target, path: displayPath, reason: violation)
                    continue
                }

                // Guard 2 — user-chosen folders must not CONTAIN credential/session data.
                if target.category == .customFolder {
                    switch ProtectedContentInspector.inspect(root: target.url, homeDirectory: homeDirectory) {
                    case .clean:
                        break
                    case .containsProtected(let offendingPath):
                        recordFailure(
                            target,
                            path: displayPath,
                            reason: "Contains protected credential/session data (\(offendingPath)). Trash its subfolders individually."
                        )
                        continue
                    case .unverifiable:
                        recordFailure(
                            target,
                            path: displayPath,
                            reason: "Some subfolders could not be inspected (macOS permission denied), so it was not moved."
                        )
                        continue
                    case .cancelled:
                        wasCancelled = true
                    }
                    if wasCancelled { break }
                }
            }

            do {
                switch target.cleaningAction {
                case .deleteUnavailableSimulators:
                    _ = try await cliRunner.deleteUnavailableXcodeSimulators()
                    if startedAsDryRun || AppConfig.isDryRunMode {
                        simulatedCount += 1
                        simulatedBytes += target.sizeInBytes
                    } else {
                        performedRealOperation = true
                    }
                    cleanedBytes += target.sizeInBytes
                    cleanedIDs.append(target.id)

                case .trashFile:
                    let outcome = try await performSafeTrash(
                        of: target,
                        displayPath: displayPath,
                        position: index + 1,
                        total: totalCount,
                        startedAsDryRun: startedAsDryRun
                    )
                    switch outcome {
                    case .moved:
                        performedRealOperation = true
                        cleanedBytes += target.sizeInBytes
                    case .simulated:
                        simulatedCount += 1
                        simulatedBytes += target.sizeInBytes
                        cleanedBytes += target.sizeInBytes
                    case .alreadyAbsent:
                        break // already gone: prune from the tree, but never claim reclaimed bytes
                    }
                    cleanedIDs.append(target.id)
                }
            } catch is CancellationError {
                wasCancelled = true
                break
            } catch {
                recordFailure(target, path: displayPath, reason: error.localizedDescription)
                continue
            }

            completedCount += 1
            emitProgress(name: target.name, path: displayPath)
        }

        let reportedAsDryRun = startedAsDryRun || (!performedRealOperation && simulatedCount > 0)

        if reportedAsDryRun {
            Self.logDryRun(
                "=== DRY RUN \(wasCancelled ? "CANCELLED" : "COMPLETE"): simulated \(simulatedCount) item(s) / \(ByteSizeFormatter.string(fromByteCount: simulatedBytes)); blocked \(failures.count); 0 filesystem modifications performed ==="
            )
        }

        continuation.yield(
            .finished(
                CleanSummaryResult(
                    cleanedBytes: cleanedBytes,
                    cleanedItemIDs: cleanedIDs,
                    failures: failures,
                    wasDryRun: reportedAsDryRun,
                    wasCancelled: wasCancelled
                )
            )
        )
        continuation.finish()
    }

    /// Returns a human-readable reason if the target must never be trashed, otherwise `nil`.
    private nonisolated static func safetyViolation(
        for target: TrashTargetItem,
        homeDirectory: URL
    ) -> String? {
        guard target.url.isFileURL else {
            return "Not a local file URL."
        }
        if AppConfig.isProtectedForDeletion(target.url, homeDirectory: homeDirectory) {
            return "Blocked by un-bypassable credential/system safety guard."
        }
        return nil
    }

    private func performSafeTrash(
        of target: TrashTargetItem,
        displayPath: String,
        position: Int,
        total: Int,
        startedAsDryRun: Bool
    ) async throws -> TrashOutcome {
        let sizeText = ByteSizeFormatter.string(fromByteCount: target.sizeInBytes)
        let fileManager = FileManager.default

        // Dry-run is re-read immediately before the filesystem call, so flipping the Settings toggle
        // mid-run can only ever make the run SAFER.
        if startedAsDryRun || AppConfig.isDryRunMode {
            var isDirectory: ObjCBool = false
            let exists = fileManager.fileExists(atPath: target.url.path, isDirectory: &isDirectory)
            Self.logDryRun(
                "(\(position)/\(total)) WOULD move to Trash → \(displayPath) | \(isDirectory.boolValue ? "directory" : "file") | category=\(target.category.rawValue) | size=\(sizeText) | exists=\(exists) | API=FileManager.trashItem(at:resultingItemURL:) — no filesystem call made"
            )

            let delaySeconds = max(0.03, AppConfig.mockScanDelay)
            try await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
            return .simulated
        }

        guard fileManager.fileExists(atPath: target.url.path) else {
            Self.logger.debug("Item already absent before trashing: \(displayPath, privacy: .public)")
            return .alreadyAbsent
        }

        // EXCLUSIVELY uses macOS native Trash API so every item can be restored from the Bin.
        try fileManager.trashItem(at: target.url, resultingItemURL: nil)
        Self.logger.info("Moved to macOS Bin: \(displayPath, privacy: .public) (\(sizeText, privacy: .public))")
        return .moved
    }

    private nonisolated static func logDryRun(_ message: String) {
        let line = "[SmartDiskCleaner][DRY RUN] \(message)"
        logger.notice("\(line, privacy: .public)")
        print(line)
    }
}
