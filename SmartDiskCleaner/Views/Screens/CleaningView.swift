//
//  CleaningView.swift
//  SmartDiskCleaner
//

import SwiftUI

/// Screen 4: Smooth determinate cleaning progress screen showing circular + linear progress,
/// active file path, reclaimed byte count, and a graceful Cancel button.
struct CleaningView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var viewModel: AppStateViewModel

    @State private var isCancelHovered = false

    var body: some View {
        VStack(spacing: 18) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cleaning Your Mac")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    Text(
                        viewModel.lastCleanWasDryRun
                            ? "Dry-Run Simulation active — logging items without modifying files"
                            : "Moving selected items safely to the macOS Bin"
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if viewModel.lastCleanWasDryRun {
                    HStack(spacing: 5) {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.system(size: 11))
                        Text("Dry-Run Mode")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(SmartDiskTheme.amberAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(SmartDiskTheme.amberAccent.opacity(0.16))
                    )
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 4)

            Spacer(minLength: 4)

            // Center Circular Rotating Percentage Ring
            CircularProgressView(
                progress: viewModel.cleanProgress,
                title: "Cleaning",
                subtitle: "\(viewModel.completedCleaningCount) of \(max(1, viewModel.totalCleaningCount)) items",
                diameter: 188,
                accentColors: [SmartDiskTheme.amberGlowStart, SmartDiskTheme.successStart]
            )

            // Smooth Determinate Linear Progress Bar + Reclaimed Readout
            VStack(spacing: 10) {
                HStack {
                    Text(viewModel.currentCleaningItemName.isEmpty ? "Preparing…" : viewModel.currentCleaningItemName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    Text("\(viewModel.formattedCleanedSize) reclaimed")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(SmartDiskTheme.amberAccent)
                        .contentTransition(.numericText())
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))

                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [SmartDiskTheme.amberGlowStart, SmartDiskTheme.successStart],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(8, proxy.size.width * min(max(viewModel.cleanProgress, 0), 1)))
                            .animation(.easeOut(duration: 0.22), value: viewModel.cleanProgress)
                    }
                }
                .frame(height: 8)

                // Monospaced active path
                HStack(spacing: 8) {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text(viewModel.currentCleaningPath.isEmpty ? "…" : viewModel.currentCleaningPath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(14)
            .frame(maxWidth: 540)
            .frostedCard(cornerRadius: 12)

            Spacer(minLength: 4)

            // Bottom Cancel Control (stops gracefully between items)
            HStack {
                Text("Cancelling stops safely between items and keeps remaining items intact.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)

                Spacer()

                Button {
                    viewModel.cancelCleaning()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                        Text(viewModel.isCleanCancelRequested ? "Stopping…" : "Cancel")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(
                        Capsule(style: .continuous)
                            .fill(
                                colorScheme == .dark
                                    ? Color.white.opacity(isCancelHovered ? 0.18 : 0.11)
                                    : Color.black.opacity(isCancelHovered ? 0.12 : 0.07)
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.12),
                                        lineWidth: 1
                                    )
                            )
                    )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .onHover { hovering in
                    isCancelHovered = hovering
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 18)
        }
    }
}

#Preview {
    ZStack {
        FrostedWindowBackground()
        CleaningView(viewModel: AppStateViewModel.previewFixture(screen: .cleaning))
    }
    .frame(width: 800, height: 540)
}
