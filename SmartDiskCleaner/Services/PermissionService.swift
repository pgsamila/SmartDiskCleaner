//
//  PermissionService.swift
//  SmartDiskCleaner
//

import Foundation

/// Result of the Full Disk Access (FDA) probe.
nonisolated enum FullDiskAccessStatus: Sendable, Equatable {
    case granted
    case denied
    case unknown
}

/// Detects macOS Full Disk Access without touching any user data or any path on the protected blacklist.
nonisolated enum PermissionService {
    /// System TCC database. It is readable only by processes holding Full Disk Access, so a plain
    /// read-only `open(2)` + `close(2)` (no bytes are read) is a reliable, side-effect-free probe.
    private static let probePath = "/Library/Application Support/com.apple.TCC/TCC.db"

    static let fullDiskAccessSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
    )

    /// Cheap (single syscall) and safe to call from any thread.
    static func currentFullDiskAccessStatus() -> FullDiskAccessStatus {
        guard FileManager.default.fileExists(atPath: probePath) else {
            return .unknown
        }

        let descriptor = open(probePath, O_RDONLY)
        if descriptor >= 0 {
            close(descriptor)
            return .granted
        }

        let failureCode = errno
        if failureCode == EPERM || failureCode == EACCES {
            return .denied
        }
        return .unknown
    }
}
