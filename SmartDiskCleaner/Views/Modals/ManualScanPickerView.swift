//
//  ManualScanPickerView.swift
//  SmartDiskCleaner
//

import AppKit
import SwiftUI

/// Modal sheet enabling users to choose specific directories via `NSOpenPanel` for a Custom / Manual Scan.
struct ManualScanPickerView: View {
    @Environment(\.dismiss) private var dismiss

    let onStartManualScan: ([URL]) -> Void

    @State private var selectedDirectories: [URL] = []
    @State private var blockedNotice: String?

    private var quickSuggestions: [(title: String, icon: String, url: URL)] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates: [(String, String, URL)] = [
            ("Downloads", "arrow.down.circle", home.appendingPathComponent("Downloads")),
            ("User Caches", "internaldrive", home.appendingPathComponent("Library/Caches")),
            ("Developer", "hammer", home.appendingPathComponent("Library/Developer")),
            ("Movies", "film", home.appendingPathComponent("Movies"))
        ]
        return candidates.filter {
            FileManager.default.fileExists(atPath: $0.2.path) && !AppConfig.isProtectedPath($0.2)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(SmartDiskTheme.amberAccent.opacity(0.18))
                        .frame(width: 44, height: 44)
                    Image(systemName: "folder.badge.magnifyingglass")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(SmartDiskTheme.amberAccent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Custom / Manual Scan")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                    Text("Choose folders to inspect for large clutter. Protected credential folders are always skipped.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            // Quick suggestions
            if !quickSuggestions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Quick Add Common Locations")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)

                    HStack(spacing: 8) {
                        ForEach(quickSuggestions, id: \.url) { suggestion in
                            let alreadyAdded = selectedDirectories.contains(suggestion.url)
                            Button {
                                toggleDirectory(suggestion.url)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: alreadyAdded ? "checkmark.circle.fill" : suggestion.icon)
                                        .font(.system(size: 11))
                                    Text(suggestion.title)
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .foregroundStyle(alreadyAdded ? Color.white : Color.primary)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(alreadyAdded ? SmartDiskTheme.amberAccent : Color.primary.opacity(0.08))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Selected folders box
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Selected Folders (\(selectedDirectories.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)

                    Spacer()

                    Button {
                        presentFolderOpenPanel()
                    } label: {
                        Label("Browse Folders…", systemImage: "plus.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.link)
                }

                if selectedDirectories.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 26))
                            .foregroundStyle(.secondary)
                        Text("No folders chosen yet")
                            .font(.system(size: 13, weight: .medium))
                        Text("Click “Browse Folders…” or select a quick location above.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .frostedCard(cornerRadius: 12)
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(selectedDirectories, id: \.self) { url in
                                HStack(spacing: 8) {
                                    Image(systemName: "folder.fill")
                                        .foregroundStyle(SmartDiskTheme.amberAccent)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(url.lastPathComponent)
                                            .font(.system(size: 12.5, weight: .semibold))
                                        Text(AppConfig.displayPath(for: url))
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Button {
                                        selectedDirectories.removeAll { $0 == url }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frostedCard(cornerRadius: 8)
                            }
                        }
                    }
                    .frame(maxHeight: 145)
                }
            }

            if let blockedNotice {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(SafetyRating.caution.tintColor)
                    Text(blockedNotice)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(SafetyRating.caution.tintColor.opacity(0.12))
                )
            }

            Divider()

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    let urls = selectedDirectories
                    dismiss()
                    onStartManualScan(urls)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                        Text("Start Manual Scan")
                            .fontWeight(.semibold)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .foregroundStyle(.white)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                selectedDirectories.isEmpty
                                    ? LinearGradient(colors: [.gray.opacity(0.5)], startPoint: .leading, endPoint: .trailing)
                                    : SmartDiskTheme.amberGradient
                            )
                    )
                }
                .buttonStyle(.plain)
                .disabled(selectedDirectories.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 480)
    }

    private func toggleDirectory(_ url: URL) {
        if let idx = selectedDirectories.firstIndex(of: url) {
            selectedDirectories.remove(at: idx)
        } else {
            addDirectories([url])
        }
    }

    private func presentFolderOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = "Choose Folder(s) to Scan"
        panel.message = "SmartDisk Cleaner will measure folder contents without deleting anything automatically."
        panel.prompt = "Select"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false

        if panel.runModal() == .OK {
            addDirectories(panel.urls)
        }
    }

    private func addDirectories(_ urls: [URL]) {
        var blockedNames: [String] = []
        for url in urls {
            let standardized = url.standardizedFileURL
            if AppConfig.isProtectedPath(standardized) {
                blockedNames.append(standardized.lastPathComponent)
                continue
            }
            if !selectedDirectories.contains(standardized) {
                selectedDirectories.append(standardized)
            }
        }

        if !blockedNames.isEmpty {
            blockedNotice = "Blocked protected folder(s): \(blockedNames.joined(separator: ", ")). Browser profiles, Keychains, messaging sessions, and iCloud Drive cannot be scanned."
        } else {
            blockedNotice = nil
        }
    }
}

#Preview {
    ManualScanPickerView(onStartManualScan: { _ in })
}
