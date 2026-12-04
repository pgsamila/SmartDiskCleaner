//
//  ScanCategory.swift
//  SmartDiskCleaner
//

import Foundation
import SwiftUI

/// Logical classification of reclaimable storage categories scanned by SmartDiskCleaner.
nonisolated enum ScanCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case xcode
    case android
    case packageManagers
    case creativeTools
    case systemLogs
    case staleDownloads
    case unusedApps
    case customFolder

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .xcode:
            return "Xcode & Apple Dev"
        case .android:
            return "Android & Gradle"
        case .packageManagers:
            return "Package Managers"
        case .creativeTools:
            return "Creative & Game Engines"
        case .systemLogs:
            return "System & Logs"
        case .staleDownloads:
            return "Stale Downloads"
        case .unusedApps:
            return "Unused Applications"
        case .customFolder:
            return "Custom Folder Scan"
        }
    }

    /// Top-level grouping name used to organize results into a clean macOS hierarchy.
    var rootGroupTitle: String {
        switch self {
        case .xcode, .android, .packageManagers:
            return "Developer Environments"
        case .creativeTools:
            return "Creative Tools & Game Engines"
        case .systemLogs:
            return "System & Logs"
        case .staleDownloads:
            return "Stale Downloads"
        case .unusedApps:
            return "Unused Applications"
        case .customFolder:
            return "Manual Scan Results"
        }
    }

    var iconName: String {
        switch self {
        case .xcode:
            return "hammer.fill"
        case .android:
            return "cpu.fill"
        case .packageManagers:
            return "shippingbox.fill"
        case .creativeTools:
            return "film.stack.fill"
        case .systemLogs:
            return "doc.text.magnifyingglass"
        case .staleDownloads:
            return "arrow.down.circle.fill"
        case .unusedApps:
            return "app.dashed"
        case .customFolder:
            return "folder.badge.magnifyingglass"
        }
    }

    var groupIconName: String {
        switch self {
        case .xcode, .android, .packageManagers:
            return "chevron.left.forwardslash.chevron.right"
        case .creativeTools:
            return "paintbrush.pointed.fill"
        case .systemLogs:
            return "gearshape.2.fill"
        case .staleDownloads:
            return "tray.and.arrow.down.fill"
        case .unusedApps:
            return "square.grid.2x2.fill"
        case .customFolder:
            return "folder.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .xcode:
            return Color(red: 0.30, green: 0.65, blue: 0.98)
        case .android:
            return Color(red: 0.35, green: 0.78, blue: 0.45)
        case .packageManagers:
            return Color(red: 0.95, green: 0.62, blue: 0.25)
        case .creativeTools:
            return Color(red: 0.76, green: 0.46, blue: 0.96)
        case .systemLogs:
            return Color(red: 0.56, green: 0.66, blue: 0.78)
        case .staleDownloads:
            return Color(red: 0.96, green: 0.74, blue: 0.26)
        case .unusedApps:
            return Color(red: 0.94, green: 0.47, blue: 0.55)
        case .customFolder:
            return Color(red: 0.42, green: 0.76, blue: 0.86)
        }
    }

    var defaultSafetyRating: SafetyRating {
        switch self {
        case .xcode, .packageManagers, .creativeTools, .systemLogs:
            return .safeToRebuild
        case .android, .staleDownloads, .unusedApps:
            return .reviewRecommended
        case .customFolder:
            return .caution
        }
    }

    var sortOrder: Int {
        switch self {
        case .xcode: return 0
        case .android: return 1
        case .packageManagers: return 2
        case .creativeTools: return 3
        case .systemLogs: return 4
        case .staleDownloads: return 5
        case .unusedApps: return 6
        case .customFolder: return 7
        }
    }
}
