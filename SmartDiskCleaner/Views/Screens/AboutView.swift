//
//  AboutView.swift
//  SmartDiskCleaner
//

import AppKit
import SwiftUI

/// Screen 6: About view sharing the origins of SmartDiskCleaner on a 256GB M1 Mac mini,
/// safety guarantees, and PocketKit attribution.
struct AboutView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var viewModel: AppStateViewModel

    var body: some View {
        VStack(spacing: 18) {
            // Top Navigation Back Button
            HStack {
                Button {
                    viewModel.returnToHome()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Back to Home")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frostedCard(cornerRadius: 8)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)

                Spacer()
            }
            .padding(.horizontal, 24)

            Spacer(minLength: 0)

            // App Icon & Title
            VStack(spacing: 10) {
                if let appIcon = NSImage(named: NSImage.applicationIconName) {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 82, height: 82)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(SmartDiskTheme.amberGradient)
                            .frame(width: 68, height: 68)
                            .shadow(color: SmartDiskTheme.amberGlowEnd.opacity(0.40), radius: 14, y: 4)

                        Image(systemName: "internaldrive.fill")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }

                Text(AppConfig.appName)
                    .font(.system(size: 22, weight: .bold, design: .rounded))

                Text("Version \(AppConfig.appVersion) • Crafted by \(AppConfig.organizationName)")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            // Origin Story Card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "macmini.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(SmartDiskTheme.amberAccent)
                    Text("Why I Built SmartDisk Cleaner")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }

                Text("I built this tool to clean my own macOS installation on a 256GB M1 Mac mini, where Xcode DerivedData, iOS Simulators, Gradle caches, npm packages, and creative render caches routinely devoured tens of gigabytes overnight. Instead of running risky terminal scripts or losing browser logins, I wanted a calm, transparent native utility that only sends clutter safely to the macOS Bin — and now you can use it too.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: 560, alignment: .leading)
            .frostedCard(cornerRadius: 14)

            // Safety Guarantees Strip
            HStack(spacing: 12) {
                SafetyPillarCard(
                    icon: "trash.circle.fill",
                    tint: SafetyRating.safeToRebuild.tintColor,
                    title: "Always Uses Bin",
                    subtitle: "Native trashItem API only — never rm -rf."
                )

                SafetyPillarCard(
                    icon: "lock.shield.fill",
                    tint: SmartDiskTheme.amberAccent,
                    title: "Zero Session Loss",
                    subtitle: "Browsers, Keychains & iCloud are blacklisted."
                )

                SafetyPillarCard(
                    icon: "cpu.fill",
                    tint: ScanCategory.xcode.accentColor,
                    title: "Built for Apple Silicon",
                    subtitle: "Parallel Swift Concurrency on macOS 14+."
                )
            }
            .frame(maxWidth: 560)

            Spacer(minLength: 0)

            // Links & Attribution Footer
            HStack(spacing: 16) {
                Link(destination: AppConfig.githubURL) {
                    HStack(spacing: 5) {
                        Image(systemName: "link")
                        Text("GitHub Repository")
                    }
                    .font(.system(size: 12, weight: .medium))
                }

                Text("•")
                    .foregroundStyle(.tertiary)

                Text("MIT License • \(AppConfig.bundleIdentifier)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.bottom, 18)
        }
    }
}

private struct SafetyPillarCard: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(tint)

            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))

            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedCard(cornerRadius: 12)
    }
}

#Preview {
    ZStack {
        FrostedWindowBackground()
        AboutView(viewModel: AppStateViewModel())
    }
    .frame(width: 800, height: 540)
}
