//
//  CLIProcessRunner.swift
//  SmartDiskCleaner
//

import Foundation
import os

/// Captured output from executing a macOS command-line tool via `Process`.
nonisolated struct CLIProcessResult: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String

    var succeeded: Bool { exitCode == 0 }
}

/// Metadata for an unavailable Xcode CoreSimulator device discovered via `simctl`.
nonisolated struct UnavailableSimulatorInfo: Identifiable, Sendable {
    let id: String // UDID
    let name: String
    let runtimeIdentifier: String
    let deviceDirectoryURL: URL
    let sizeInBytes: Int64
}

nonisolated enum CLIProcessError: LocalizedError, Sendable {
    case executableNotFound(String)
    case executionFailed(command: String, exitCode: Int32, stderr: String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "Executable not found at \(path)."
        case .executionFailed(let command, let exitCode, let stderr):
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if detail.isEmpty {
                return "\(command) exited with status \(exitCode)."
            }
            return "\(command) failed (\(exitCode)): \(detail)"
        case .cancelled:
            return "Command execution was cancelled."
        }
    }
}

/// Safe async wrapper around `Foundation.Process` for read-only inspection and `xcrun simctl`.
actor CLIProcessRunner {
    private static let logger = Logger(
        subsystem: AppConfig.bundleIdentifier,
        category: "CLIProcessRunner"
    )

    private static let xcrunURL = URL(fileURLWithPath: "/usr/bin/xcrun")

    /// Runs a subprocess asynchronously with full Swift concurrency cancellation support.
    func run(
        executableURL: URL,
        arguments: [String],
        timeout: TimeInterval = 120
    ) async throws -> CLIProcessResult {
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw CLIProcessError.executableNotFound(executableURL.path)
        }

        try Task.checkCancellation()

        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // Cancellation may arrive before the process exists; bail out before spawning reader threads.
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }

                let outputGroup = DispatchGroup()
                let dataLock = OSAllocatedUnfairLock(initialState: (stdout: Data(), stderr: Data()))

                outputGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    dataLock.withLock { $0.stdout = data }
                    outputGroup.leave()
                }

                outputGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    dataLock.withLock { $0.stderr = data }
                    outputGroup.leave()
                }

                process.terminationHandler = { finishedProcess in
                    outputGroup.notify(queue: DispatchQueue.global(qos: .utility)) {
                        let captured = dataLock.withLock { $0 }
                        let stdout = String(data: captured.stdout, encoding: .utf8) ?? ""
                        let stderr = String(data: captured.stderr, encoding: .utf8) ?? ""
                        let result = CLIProcessResult(
                            exitCode: finishedProcess.terminationStatus,
                            stdout: stdout,
                            stderr: stderr
                        )
                        continuation.resume(returning: result)
                    }
                }

                do {
                    try process.run()

                    // Watchdog: a wedged CoreSimulator service must never freeze the scan or clean.
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                        if process.isRunning {
                            process.terminate()
                        }
                    }
                } catch {
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }

    /// Read-only inspection of unavailable Xcode CoreSimulator devices.
    func listUnavailableXcodeSimulators(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) async -> [UnavailableSimulatorInfo] {
        guard FileManager.default.isExecutableFile(atPath: Self.xcrunURL.path) else {
            return []
        }

        do {
            let result = try await run(
                executableURL: Self.xcrunURL,
                arguments: ["simctl", "list", "devices", "unavailable", "-j"]
            )
            guard result.succeeded, let data = result.stdout.data(using: .utf8) else {
                return []
            }
            return parseUnavailableSimulators(from: data, homeDirectory: homeDirectory)
        } catch {
            Self.logger.debug("Skipping unavailable simulator check: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    /// Removes unavailable Xcode simulators via `xcrun simctl delete unavailable`.
    /// Respects `AppConfig.isDryRunMode` strictly.
    func deleteUnavailableXcodeSimulators() async throws -> CLIProcessResult {
        if AppConfig.isDryRunMode {
            let message = "[SmartDiskCleaner][DRY RUN] Simulated CLI command: xcrun simctl delete unavailable"
            Self.logger.notice("\(message, privacy: .public)")
            print(message)
            let delayNanoseconds = UInt64(max(0.05, AppConfig.mockScanDelay) * 1_000_000_000)
            try await Task.sleep(nanoseconds: delayNanoseconds)
            return CLIProcessResult(exitCode: 0, stdout: "Dry-run simulated simctl delete unavailable", stderr: "")
        }

        let result = try await run(
            executableURL: Self.xcrunURL,
            arguments: ["simctl", "delete", "unavailable"]
        )
        if !result.succeeded {
            throw CLIProcessError.executionFailed(
                command: "xcrun simctl delete unavailable",
                exitCode: result.exitCode,
                stderr: result.stderr
            )
        }
        return result
    }

    private func parseUnavailableSimulators(
        from jsonData: Data,
        homeDirectory: URL
    ) -> [UnavailableSimulatorInfo] {
        struct SimctlOutput: Decodable {
            let devices: [String: [SimDevice]]
        }
        struct SimDevice: Decodable {
            let udid: String
            let name: String
            let isAvailable: Bool?
        }

        guard let decoded = try? JSONDecoder().decode(SimctlOutput.self, from: jsonData) else {
            return []
        }

        let devicesRoot = homeDirectory
            .appendingPathComponent("Library/Developer/CoreSimulator/Devices", isDirectory: true)
        var results: [UnavailableSimulatorInfo] = []

        for (runtime, devices) in decoded.devices {
            for device in devices {
                if Task.isCancelled { return results }
                if device.isAvailable == true { continue }

                let deviceDir = devicesRoot.appendingPathComponent(device.udid, isDirectory: true)
                let size = DirectorySizeCalculator.calculateSize(of: deviceDir)
                results.append(
                    UnavailableSimulatorInfo(
                        id: device.udid,
                        name: device.name,
                        runtimeIdentifier: runtime,
                        deviceDirectoryURL: deviceDir,
                        sizeInBytes: size
                    )
                )
            }
        }

        return results.sorted { $0.sizeInBytes > $1.sizeInBytes }
    }
}
