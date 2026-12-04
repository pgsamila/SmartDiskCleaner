//
//  ScanningView.swift
//  SmartDiskCleaner
//

import SwiftUI

/// Screen 2: Live scanning screen featuring a smooth pulsing circular progress gauge,
/// live monospaced path readout, running detected metrics, and responsive Stop Scan button.
struct ScanningView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var viewModel: AppStateViewModel

    @State private var isStopHovered = false

    var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 6)

            // Center Circular Pulsing Gauge
            CircularProgressView(
                progress: viewModel.scanProgress,
                title: "Scanning…",
                subtitle: "Please wait",
                diameter: 204
            )

            // Live Detection Metrics Row
            HStack(spacing: 14) {
                MetricPill(
                    icon: "doc.on.doc.fill",
                    label: "Items Found",
                    value: "\(viewModel.detectedItemCount)"
                )

                MetricPill(
                    icon: "externaldrive.fill",
                    label: "Cleanable Size",
                    value: viewModel.formattedTotalDetectedSize
                )
            }

            // Live Monospaced Path Readout
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(SmartDiskTheme.amberAccent)

                Text(viewModel.currentScanningPath.isEmpty ? "Scanning your Mac…" : viewModel.currentScanningPath)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(.easeOut(duration: 0.12), value: viewModel.currentScanningPath)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(maxWidth: 560)
            .frostedCard(cornerRadius: 10)

            Spacer(minLength: 6)

            // Bottom Control Bar with Responsive Stop Scan Button
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("Read-only scan • Browser sessions & Keychains excluded")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                Button {
                    viewModel.stopScan()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Stop Scan")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(colorScheme == .dark ? .white : Color(red: 0.72, green: 0.14, blue: 0.16))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(
                        Capsule(style: .continuous)
                            .fill(
                                SmartDiskTheme.dangerStart.opacity(
                                    colorScheme == .dark
                                        ? (isStopHovered ? 0.34 : 0.22)
                                        : (isStopHovered ? 0.20 : 0.12)
                                )
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(SmartDiskTheme.dangerStart.opacity(0.45), lineWidth: 1)
                            )
                    )
                    .scaleEffect(isStopHovered ? 1.02 : 1.0)
                    .animation(.easeOut(duration: 0.14), value: isStopHovered)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .onHover { hovering in
                    isStopHovered = hovering
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 18)
        }
    }
}

private struct MetricPill: View {
    let icon: String
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SmartDiskTheme.amberAccent)

            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .frostedCard(cornerRadius: 20)
    }
}

#Preview {
    ZStack {
        FrostedWindowBackground()
        ScanningView(viewModel: AppStateViewModel.previewFixture(screen: .scanning))
    }
    .frame(width: 800, height: 540)
}
