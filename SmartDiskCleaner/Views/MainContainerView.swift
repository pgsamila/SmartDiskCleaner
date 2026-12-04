//
//  MainContainerView.swift
//  SmartDiskCleaner
//

import AppKit
import SwiftUI

/// Root container orchestrating the frosted window backdrop, unified macOS toolbar,
/// smooth transitions across all 6 screens, and shared Help / Settings / Manual Scan sheets.
struct MainContainerView: View {
    @Bindable var viewModel: AppStateViewModel

    var body: some View {
        ZStack {
            FrostedWindowBackground(
                ambientIntensity: viewModel.currentScreen == .home ? 1.15 : 0.75
            )

            screenContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.easeInOut(duration: 0.24), value: viewModel.currentScreen)
        }
        .frame(
            minWidth: AppConfig.minWindowWidth,
            minHeight: AppConfig.minWindowHeight
        )
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    viewModel.showHelpSheet = true
                } label: {
                    Label("Help & FAQ", systemImage: "questionmark.circle")
                        .labelStyle(.titleOnly)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
                .help("View Help & Safety FAQ")
            }

            ToolbarItem(placement: .principal) {
                Text("\(AppConfig.appName) V\(AppConfig.appVersion)")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary.opacity(0.9))
            }

            ToolbarItem(placement: .automatic) {
                Button {
                    viewModel.showSettingsSheet = true
                } label: {
                    Image(systemName: viewModel.isDryRunMode ? "gearshape.fill" : "gearshape")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(viewModel.isDryRunMode ? SmartDiskTheme.amberAccent : .secondary)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
                .help("SmartDisk Cleaner Settings (Dry-Run Mode & Safety)")
            }
        }
        .task { await viewModel.refreshFullDiskAccessStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // The user may have just granted Full Disk Access in System Settings.
            Task { await viewModel.refreshFullDiskAccessStatus() }
        }
        .sheet(isPresented: $viewModel.showManualScanPicker) {
            ManualScanPickerView { directories in
                viewModel.startManualScan(directories: directories)
            }
        }
        .sheet(isPresented: $viewModel.showHelpSheet) {
            HelpFAQSheet(
                hasFullDiskAccessHint: viewModel.appearsToHaveFullDiskAccess,
                onOpenFullDiskAccess: {
                    viewModel.openFullDiskAccessSettings()
                }
            )
        }
        .sheet(isPresented: $viewModel.showSettingsSheet) {
            SmartDiskSettingsView(viewModel: viewModel, isPresentedAsSheet: true)
        }
    }

    @ViewBuilder
    private var screenContent: some View {
        switch viewModel.currentScreen {
        case .home:
            HomeView(viewModel: viewModel)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))

        case .scanning:
            ScanningView(viewModel: viewModel)
                .transition(.opacity)

        case .resultsTree:
            ResultsTreeView(viewModel: viewModel)
                .transition(.opacity)

        case .cleaning:
            CleaningView(viewModel: viewModel)
                .transition(.opacity)

        case .summary:
            SummaryView(viewModel: viewModel)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))

        case .about:
            AboutView(viewModel: viewModel)
                .transition(.opacity.combined(with: .move(edge: .trailing)))
        }
    }
}

// MARK: - Help & FAQ Sheet

struct HelpFAQSheet: View {
    @Environment(\.dismiss) private var dismiss

    let hasFullDiskAccessHint: Bool
    let onOpenFullDiskAccess: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(SmartDiskTheme.amberAccent.opacity(0.18))
                        .frame(width: 42, height: 42)
                    Image(systemName: "questionmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(SmartDiskTheme.amberAccent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Help & Safety FAQ")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                    Text("How SmartDisk Cleaner protects your Mac while reclaiming space")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    FAQCard(
                        icon: "trash.circle.fill",
                        tint: SafetyRating.safeToRebuild.tintColor,
                        question: "Are files permanently deleted?",
                        answer: "Never. Every file removal uses macOS's native FileManager.trashItem API to move items safely into your macOS Bin. Open Finder → Bin and choose “Put Back” anytime to restore an item."
                    )

                    FAQCard(
                        icon: "lock.shield.fill",
                        tint: SmartDiskTheme.amberAccent,
                        question: "Will I lose browser logins, cookies, or messages?",
                        answer: "No. An un-bypassable blacklist permanently excludes Google Chrome, Brave, Arc, Edge, Firefox, Safari, WhatsApp, Teams, Slack, Discord, Messages, Mail, Keychains, Accounts, and iCloud Drive."
                    )

                    FAQCard(
                        icon: "checkmark.shield.fill",
                        tint: ScanCategory.xcode.accentColor,
                        question: "What do the safety badges mean?",
                        answer: "• Safe to Rebuild (Green): Automatically regenerated caches (DerivedData, Gradle, npm, Homebrew, render caches).\n• Review Recommended (Amber): Xcode Archives, Android system images, installers > 60 days old, and apps unopened for > 90 days.\n• Caution (Red): Folders selected via Custom / Manual Scan — review before trashing."
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: hasFullDiskAccessHint ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .foregroundStyle(hasFullDiskAccessHint ? SafetyRating.safeToRebuild.tintColor : SmartDiskTheme.amberAccent)
                            Text("Full Disk Access Permission")
                                .font(.system(size: 13, weight: .semibold))
                        }

                        Text("To accurately inspect system logs, caches, and application metadata outside the App Store sandbox, macOS may require Full Disk Access for SmartDisk Cleaner. Folders macOS refuses to open are skipped safely and reported — the scan never fails. After enabling access in System Settings, quit and reopen the app.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)

                        Button {
                            onOpenFullDiskAccess()
                        } label: {
                            Label("Open System Settings → Full Disk Access", systemImage: "gearshape")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frostedCard(cornerRadius: 10)
                }
            }
            .frame(maxHeight: 340)

            Divider()

            HStack {
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 500)
    }
}

private struct FAQCard: View {
    let icon: String
    let tint: Color
    let question: String
    let answer: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Text(question)
                    .font(.system(size: 13, weight: .semibold))
            }
            Text(answer)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedCard(cornerRadius: 10)
    }
}

// MARK: - Settings View (Explicit Dry-Run Mode Toggle & Safety Audit)

struct SmartDiskSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: AppStateViewModel
    var isPresentedAsSheet: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(SmartDiskTheme.amberAccent.opacity(0.18))
                        .frame(width: 40, height: 40)
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(SmartDiskTheme.amberAccent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("SmartDisk Cleaner Settings")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text("Execution safety mode and un-bypassable exclusions")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            // Explicit Dry-Run Toggle Section
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $viewModel.isDryRunMode) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("Antigravity Dry-Run Mode")
                                .font(.system(size: 13, weight: .semibold))
                            if AppConfig.isDebugBuild {
                                Text("DEFAULT IN DEBUG")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .foregroundStyle(SmartDiskTheme.amberAccent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(SmartDiskTheme.amberAccent.opacity(0.16))
                                    )
                            }
                        }
                        Text(
                            viewModel.isDryRunMode
                                ? "Enabled: All deletions are simulated and logged to console. Zero files on disk are modified."
                                : "Disabled: Confirmed items will be safely moved to the macOS Bin using FileManager.trashItem."
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)

                if !viewModel.isDryRunMode {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(SafetyRating.safeToRebuild.tintColor)
                        Text("Live Trashing is active. Items are still moved strictly to the macOS Bin and can be restored.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(14)
            .frostedCard(cornerRadius: 12)

            // Full Disk Access Quick Action
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("macOS Full Disk Access")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(
                        viewModel.appearsToHaveFullDiskAccess
                            ? "Full Disk Access appears granted."
                            : "Grant Full Disk Access to scan all system & developer caches."
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Open Settings…") {
                    viewModel.openFullDiskAccessSettings()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(12)
            .frostedCard(cornerRadius: 12)

            // Protected Exclusion List
            VStack(alignment: .leading, spacing: 6) {
                Text("Protected Paths (Always Excluded)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(AppConfig.protectedHomeRelativePaths, id: \.self) { relativePath in
                            HStack(spacing: 6) {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(SafetyRating.safeToRebuild.tintColor)
                                Text("~/\(relativePath)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 110)
                .padding(10)
                .frostedCard(cornerRadius: 10)
            }

            if isPresentedAsSheet {
                Divider()
                HStack {
                    Spacer()
                    Button("Done") {
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(width: 490)
    }
}

#Preview {
    MainContainerView(viewModel: AppStateViewModel())
        .frame(width: 800, height: 540)
}
