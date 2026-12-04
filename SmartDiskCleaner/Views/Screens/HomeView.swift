//
//  HomeView.swift
//  SmartDiskCleaner
//

import SwiftUI

/// Screen 1: Cozy frosted home stage with large glowing Quick Scan button,
/// Manual Scan trigger, Help & FAQ, Settings, and About footer.
struct HomeView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var viewModel: AppStateViewModel

    @State private var isScanHovered = false
    @State private var isScanPressed = false
    @State private var isManualHovered = false
    @State private var pulseRing = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)

            // Center Stage: Glowing Circular Quick Scan Button
            VStack(spacing: 28) {
                ZStack {
                    // Ambient outer pulse ring
                    Circle()
                        .stroke(
                            SmartDiskTheme.amberGlowStart.opacity(pulseRing ? 0.04 : 0.24),
                            lineWidth: 1.5
                        )
                        .frame(width: 222, height: 222)
                        .scaleEffect(pulseRing ? 1.12 : 0.98)

                    // Warm radiant glow halo matching design mockup
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    SmartDiskTheme.amberGlowStart.opacity(isScanHovered ? 0.48 : 0.34),
                                    SmartDiskTheme.amberGlowEnd.opacity(isScanHovered ? 0.22 : 0.14),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 68,
                                endRadius: 122
                            )
                        )
                        .frame(width: 244, height: 244)
                        .blur(radius: 4)

                    // Main clickable circular button
                    Button {
                        viewModel.startQuickScan()
                    } label: {
                        ZStack {
                            // Inner frosted disc
                            Circle()
                                .fill(scanDiscFill)
                                .frame(width: 174, height: 174)
                                .shadow(
                                    color: SmartDiskTheme.amberGlowEnd.opacity(isScanHovered ? 0.55 : 0.38),
                                    radius: isScanHovered ? 24 : 16
                                )

                            // Subtle top inner sheen
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(colorScheme == .dark ? 0.14 : 0.55),
                                            .clear
                                        ],
                                        startPoint: .top,
                                        endPoint: .center
                                    )
                                )
                                .frame(width: 166, height: 166)

                            // Glowing amber ring border
                            Circle()
                                .strokeBorder(SmartDiskTheme.amberGradient, lineWidth: isScanHovered ? 7.5 : 6.5)
                                .frame(width: 174, height: 174)

                            // Labels
                            VStack(spacing: 5) {
                                Text("Quick Scan")
                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                                    .foregroundStyle(colorScheme == .dark ? .white : .primary)

                                Text("Fast Full Scan")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .scaleEffect(isScanPressed ? 0.96 : (isScanHovered ? 1.045 : 1.0))
                        .animation(.spring(response: 0.30, dampingFraction: 0.68), value: isScanHovered)
                        .animation(.spring(response: 0.18, dampingFraction: 0.72), value: isScanPressed)
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        isScanHovered = hovering
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in isScanPressed = true }
                            .onEnded { _ in isScanPressed = false }
                    )
                    .accessibilityLabel("Quick Scan")
                    .accessibilityHint("Scans developer caches, creative caches, logs, stale downloads, and unused apps.")
                }

                // Secondary Action: Custom / Manual Scan
                Button {
                    viewModel.showManualScanPicker = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.badge.magnifyingglass")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Custom / Manual Scan")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .background(
                        Capsule(style: .continuous)
                            .fill(
                                colorScheme == .dark
                                    ? Color.white.opacity(isManualHovered ? 0.16 : 0.10)
                                    : Color.white.opacity(isManualHovered ? 0.88 : 0.68)
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        colorScheme == .dark
                                            ? Color.white.opacity(isManualHovered ? 0.28 : 0.16)
                                            : Color.black.opacity(isManualHovered ? 0.18 : 0.10),
                                        lineWidth: 1
                                    )
                            )
                    )
                    .scaleEffect(isManualHovered ? 1.02 : 1.0)
                    .animation(.easeOut(duration: 0.16), value: isManualHovered)
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isManualHovered = hovering
                }

                // Non-intrusive status after a stopped/ended scan (nothing was modified)
                if let notice = viewModel.homeNotice {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.secondary)
                        Text(notice)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frostedCard(cornerRadius: 10)
                    .transition(.opacity)
                }

                // Optional notice if a manual scan pick was blocked by the credential guard
                if let alert = viewModel.manualScanAlertMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(SmartDiskTheme.amberAccent)
                        Text(alert)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frostedCard(cornerRadius: 10)
                }
            }

            Spacer(minLength: 16)

            // Discreet Footer Bar
            HStack {
                Button {
                    viewModel.openAbout()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11))
                            .foregroundStyle(SmartDiskTheme.amberAccent)
                        Text("\(AppConfig.appName) V\(AppConfig.appVersion) • About")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("About SmartDisk Cleaner")

                Spacer()

                HStack(spacing: 10) {
                    // Non-intrusive Full Disk Access warning badge (only when the probe positively detects denial)
                    if viewModel.fullDiskAccessStatus == .denied {
                        Button {
                            viewModel.showHelpSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "lock.trianglebadge.exclamationmark")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("Limited Access")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(SafetyRating.reviewRecommended.tintColor)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(SafetyRating.reviewRecommended.tintColor.opacity(0.14))
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Full Disk Access is not granted. Some folders may be skipped. Click for help.")
                    }

                    if viewModel.isDryRunMode {
                        Button {
                            viewModel.showSettingsSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(SmartDiskTheme.amberAccent)
                                    .frame(width: 6, height: 6)
                                Text("Dry-Run Safe Mode")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(SmartDiskTheme.amberAccent)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(SmartDiskTheme.amberAccent.opacity(0.14))
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Dry-Run Mode prevents real file removals. Click to configure in Settings.")
                    }

                    Text("v\(AppConfig.appVersion)")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
                pulseRing = true
            }
        }
    }

    private var scanDiscFill: LinearGradient {
        if colorScheme == .dark {
            return LinearGradient(
                colors: [
                    Color(red: 0.25, green: 0.27, blue: 0.34),
                    Color(red: 0.19, green: 0.21, blue: 0.27)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            return LinearGradient(
                colors: [
                    Color.white.opacity(0.92),
                    Color(red: 0.93, green: 0.94, blue: 0.97)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

#Preview {
    ZStack {
        FrostedWindowBackground()
        HomeView(viewModel: AppStateViewModel())
    }
    .frame(width: 800, height: 540)
}
