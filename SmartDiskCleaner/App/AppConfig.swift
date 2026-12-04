//
//  AppConfig.swift
//  SmartDiskCleaner
//

import Foundation
import os

/// Global configuration and non-bypassable filesystem safety guards for SmartDiskCleaner.
nonisolated enum AppConfig {
    private struct State: Sendable {
        var isDryRunMode: Bool
        var mockScanDelay: Double
    }

    #if DEBUG
    static let isDebugBuild: Bool = true
    private static let initialDryRunMode: Bool = true
    #else
    static let isDebugBuild: Bool = false
    private static let initialDryRunMode: Bool = false
    #endif

    private static let stateLock = OSAllocatedUnfairLock(
        initialState: State(
            isDryRunMode: initialDryRunMode,
            mockScanDelay: 0.05
        )
    )

    /// When `true`, `TrashManagerService` simulates all removals without modifying any files on disk.
    /// Enabled by default for all `#if DEBUG` builds.
    static var isDryRunMode: Bool {
        get { stateLock.withLock { $0.isDryRunMode } }
        set { stateLock.withLock { $0.isDryRunMode = newValue } }
    }

    /// Slight per-item delay (seconds) used for smooth progress feedback and dry-run simulation.
    static var mockScanDelay: Double {
        get { stateLock.withLock { $0.mockScanDelay } }
        set { stateLock.withLock { $0.mockScanDelay = max(0, newValue) } }
    }

    static let appName = "SmartDisk Cleaner"
    static let appVersion = "1.0"
    static let organizationName = "PocketKit"
    static let bundleIdentifier = "com.pocketkit.SmartDiskCleaner"
    static let githubURL = URL(string: "https://github.com/pgsamila/SmartDiskCleaner")!

    /// Age thresholds for heuristic clutter scanners.
    static let staleDownloadAgeDays = 60
    static let unusedAppAgeDays = 90

    /// Window geometry matching Apple macOS HIG specifications.
    static let defaultWindowWidth: CGFloat = 800
    static let defaultWindowHeight: CGFloat = 540
    static let minWindowWidth: CGFloat = 760
    static let minWindowHeight: CGFloat = 500

    /// Un-bypassable protected paths relative to the current user's home directory.
    /// These directories contain browser sessions, cookies, credentials, messaging histories,
    /// keychains, and iCloud Drive state and MUST NEVER be scanned or trashed.
    ///
    /// Matching is case-insensitive, symlink-resolving, and also applied to `/Users/<anyone>/…`
    /// so other accounts' profiles are covered as well.
    static let protectedHomeRelativePaths: [String] = [
        // Browsers (all Chromium-family variants live under these roots; `Google` covers Chrome Beta/Canary)
        "Library/Application Support/Google",
        "Library/Application Support/Chromium",
        "Library/Application Support/BraveSoftware",
        "Library/Application Support/Arc",
        "Library/Application Support/Microsoft Edge",
        "Library/Application Support/com.operasoftware.Opera",
        "Library/Application Support/Vivaldi",
        "Library/Application Support/Firefox",
        "Library/Safari",
        // Messaging / collaboration session & token stores
        "Library/Containers/net.whatsapp.WhatsApp",
        "Library/Containers/net.whatsapp.WhatsApp/Data/Library/Application Support",
        "Library/Group Containers/group.net.whatsapp.WhatsApp.shared",
        "Library/Group Containers/UBF8T346G9.com.microsoft.teams",
        "Library/Containers/com.microsoft.teams2",
        "Library/Application Support/Microsoft/Teams",
        "Library/Application Support/Slack",
        "Library/Containers/com.tinyspeck.slackmacgap",
        "Library/Application Support/Discord",
        "Library/Application Support/Telegram Desktop",
        "Library/Application Support/Signal",
        "Library/Messages",
        "Library/Mail",
        // Credentials & identity
        "Library/Keychains",
        "Library/Accounts",
        "Library/Identities",
        "Library/Cookies",
        "Library/Application Support/1Password",
        "Library/Group Containers/2BUA8C4S2C.com.1password",
        "Library/Mobile Documents",
        ".ssh",
        ".gnupg",
        ".aws"
    ]

    /// Any path COMPONENT (below the home directory) whose name equals one of these is protected,
    /// no matter where it appears. Exact-name matching intentionally avoids hiding unrelated build
    /// artifacts such as `AccountsKit-abc123` in DerivedData.
    static let protectedNameComponents: Set<String> = [
        "keychains", "keychain", "accounts", "accounts3", "accounts4", "cookies", "identities"
    ]

    /// File-name suffixes that always denote credential stores.
    static let protectedNameSuffixes: [String] = [
        ".keychain", ".keychain-db", ".binarycookies"
    ]

    /// Returns `true` if a single path component is a credential/cookie/keychain/account store name.
    static func isProtectedNameComponent(_ name: String) -> Bool {
        isProtectedLowercasedName(name.lowercased())
    }

    private static func isProtectedLowercasedName(_ lowercased: String) -> Bool {
        if protectedNameComponents.contains(lowercased) { return true }
        for suffix in protectedNameSuffixes where lowercased.hasSuffix(suffix) {
            return true
        }
        return false
    }

    /// System root directories that must never be modified or trashed.
    static let protectedSystemAbsolutePaths: [String] = [
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/private/etc",
        "/private/var/db",
        "/Library/Keychains"
    ]

    /// Top-level user container directories that must never be trashed as a whole directory.
    static let protectedTopLevelTrashTargets: [String] = [
        "",
        "Library",
        "Library/Application Support",
        "Library/Caches",
        "Library/Containers",
        "Library/Group Containers",
        "Library/Developer",
        "Desktop",
        "Documents",
        "Downloads",
        "Pictures",
        "Movies",
        "Music"
    ]

    private static let protectedPathsCacheLock = OSAllocatedUnfairLock(
        initialState: [String: [String]]()
    )

    /// Resolves all absolute protected paths for the active user home directory (memoized per home root).
    static func resolvedProtectedScanPaths(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String] {
        let baseHome = normalizePath(homeDirectory.path)
        if let cached = protectedPathsCacheLock.withLock({ $0[baseHome] }) {
            return cached
        }

        let homeProtected = protectedHomeRelativePaths.map { relative in
            normalizePath(homeDirectory.appendingPathComponent(relative).path)
        }
        let resolvedHomeProtected = protectedHomeRelativePaths.map { relative in
            normalizePath(
                homeDirectory
                    .appendingPathComponent(relative)
                    .resolvingSymlinksInPath()
                    .path
            )
        }
        let systemProtected = protectedSystemAbsolutePaths.map { normalizePath($0) }
        var combined = Set<String>(homeProtected + resolvedHomeProtected + systemProtected)
        combined.remove(baseHome)
        let sorted = Array(combined).sorted()
        protectedPathsCacheLock.withLock { $0[baseHome] = sorted }
        return sorted
    }

    /// Returns only the protected paths that exist underneath `rootURL`, enabling near-zero-cost
    /// directory enumeration when traversing subtrees outside protected roots.
    static func relevantProtectedSubpaths(
        under rootURL: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String] {
        let rootVariants = normalizedPathVariants(for: rootURL)
        let allProtected = resolvedProtectedScanPaths(homeDirectory: homeDirectory)
        return allProtected.filter { protected in
            rootVariants.contains { root in
                path(protected, isSameOrDescendantOf: root)
            }
        }
    }

    /// Fast pre-filtered protection check used inside hot directory enumerator loops
    /// where symlinks are already skipped and `relevantProtected` was computed once for the root.
    static func matchesAnyProtectedPath(
        rawPath: String,
        protectedPaths: [String]
    ) -> Bool {
        guard !protectedPaths.isEmpty else { return false }
        let normalized = normalizePath(rawPath)
        for protected in protectedPaths {
            if path(normalized, isSameOrDescendantOf: protected) {
                return true
            }
        }
        return false
    }

    /// Returns `true` if `url` falls inside any un-bypassable credential, session, iCloud, or system path.
    static func isProtectedPath(
        _ url: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        let candidates = normalizedPathVariants(for: url)
        let protectedPaths = resolvedProtectedScanPaths(homeDirectory: homeDirectory)

        for candidate in candidates {
            for protected in protectedPaths {
                if path(candidate, isSameOrDescendantOf: protected) {
                    return true
                }
            }
            if matchesProtectedHomeRelative(candidate) {
                return true
            }
            if containsProtectedNameComponent(candidate, homeDirectory: homeDirectory) {
                return true
            }
        }
        return false
    }

    /// Applies the home-relative blacklist to ANY account: `/Users/<name>/<protected relative path>`.
    private static func matchesProtectedHomeRelative(_ candidate: String) -> Bool {
        let parts = candidate.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count > 2, parts[0] == "users" else { return false }
        let relative = parts.dropFirst(2).joined(separator: "/")
        for protectedRelative in protectedHomeRelativePaths {
            if path(relative, isSameOrDescendantOf: protectedRelative.lowercased()) {
                return true
            }
        }
        return false
    }

    /// True if any component below the home directory (or below `/Users/<name>` / the whole path when
    /// outside a home) is a protected credential/cookie/keychain/account name.
    private static func containsProtectedNameComponent(
        _ candidate: String,
        homeDirectory: URL
    ) -> Bool {
        let homeVariants = [
            normalizePath(homeDirectory.path),
            normalizePath(homeDirectory.resolvingSymlinksInPath().path)
        ]

        var relative = candidate
        if let home = homeVariants.first(where: { candidate.hasPrefix($0 + "/") }) {
            relative = String(candidate.dropFirst(home.count + 1))
        } else {
            let parts = candidate.split(separator: "/", omittingEmptySubsequences: true)
            if parts.count > 2, parts[0] == "users" {
                relative = parts.dropFirst(2).joined(separator: "/")
            }
        }

        for component in relative.split(separator: "/", omittingEmptySubsequences: true) {
            if isProtectedLowercasedName(String(component)) {
                return true
            }
        }
        return false
    }

    /// Strict deletion guard: blocks protected paths, top-level root/home folders, AND any
    /// ancestor directory that contains a protected path (e.g., `~/Library`).
    static func isProtectedForDeletion(
        _ url: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        if isProtectedPath(url, homeDirectory: homeDirectory) {
            return true
        }

        let candidates = normalizedPathVariants(for: url)
        let forbiddenExactRoots: Set<String> = {
            var roots: Set<String> = [
                "/",
                "/users",
                "/applications",
                "/library",
                "/volumes"
            ]
            for relative in protectedTopLevelTrashTargets {
                let target = relative.isEmpty
                    ? homeDirectory
                    : homeDirectory.appendingPathComponent(relative)
                for variant in normalizedPathVariants(for: target) {
                    roots.insert(variant)
                }
            }
            return roots
        }()

        let protectedPaths = resolvedProtectedScanPaths(homeDirectory: homeDirectory)

        for candidate in candidates {
            if forbiddenExactRoots.contains(candidate) {
                return true
            }
            // Never trash ANY account's home folder (`/Users/<name>`) or `/Users/Shared`.
            let parts = candidate.split(separator: "/", omittingEmptySubsequences: true)
            if parts.count <= 2, parts.first == "users" {
                return true
            }
            // Block deleting an ancestor of any protected path.
            for protected in protectedPaths {
                if path(protected, isSameOrDescendantOf: candidate) {
                    return true
                }
            }
        }
        return false
    }

    /// Formats a URL path using `~` shorthand when inside the current user's home directory.
    static func displayPath(
        for url: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> String {
        let path = url.standardizedFileURL.path
        let home = homeDirectory.standardizedFileURL.path
        if path == home {
            return "~"
        }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private static func normalizedPathVariants(for url: URL) -> [String] {
        let standardized = normalizePath(url.standardizedFileURL.path)
        let resolved = normalizePath(url.resolvingSymlinksInPath().standardizedFileURL.path)
        if standardized == resolved {
            return [standardized]
        }
        return [standardized, resolved]
    }

    private static func normalizePath(_ rawPath: String) -> String {
        var cleaned = (rawPath as NSString).standardizingPath
        while cleaned.count > 1 && cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        return cleaned.lowercased()
    }

    private static func path(_ candidate: String, isSameOrDescendantOf ancestor: String) -> Bool {
        if ancestor == "/" {
            return true
        }
        return candidate == ancestor || candidate.hasPrefix(ancestor + "/")
    }
}
