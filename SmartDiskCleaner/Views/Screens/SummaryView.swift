//
//  SummaryView.swift
//  SmartDiskCleaner
//

import SwiftUI

/// Screen 5: Celebratory summary displaying reclaimed storage capacity,
/// Done (return Home), Show in Bin (Finder), and Quit actions.
struct SummaryView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var viewModel: AppStateViewModel

    @State private var badgeAppeared = false
    @State private var showFailureDetails = false

    private enum Outcome {
        case success
        case partial
        case nothingCleaned
    }

    private var outcome: Outcome {
        if viewModel.cleanedBytes == 0 { return .nothingCleaned }
        return viewModel.cleanFailures.isEmpty ? .success : .partial
    }

    private var outcomeSymbolName: String {
        outcome == .nothingCleaned ? "exclamationmark.triangle.fill" : "checkmark.seal.fill"
    }

    private var headline: String {
        switch outcome {
        case .nothingCleaned:
            return viewModel.cleanFailures.isEmpty ? "No Space Was Reclaimed" : "Nothing Could Be Moved"
        case .partial:
            return viewModel.lastCleanWasDryRun ? "Dry-Run Finished With Warnings" : "Cleaned With Warnings"
        case .success:
            return viewModel.lastCleanWasDryRun ? "Dry-Run Simulation Complete" : "Your Mac is Cleaned"
        }
    }

    private var detailText: String {
        switch outcome {
        case .nothingCleaned:
            return viewModel.cleanFailures.isEmpty
                ? "The selected items were already gone, so there was nothing to move."
                : "Every selected item was blocked or failed — review the details below. No files were harmed."
        case .partial, .success:
            return viewModel.lastCleanWasDryRun
                ? "would be freed after clean (simulated — no files were modified)"
                : "was freed after clean • items are safely stored in your macOS Bin"
        }
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 10)

            // Celebration Graphic
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                SmartDiskTheme.successStart.opacity(colorScheme == .dark ? 0.34 : 0.24),
                                SmartDiskTheme.amberGlowStart.opacity(0.10),
                                .clear
                            ],
                            center: .center,
                            startRadius: 16,
                            endRadius: 86
                        )
                    )
                    .frame(width: 170, height: 170)

                Circle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.8))
                    .frame(width: 96, height: 96)
                    .overlay(
                        Circle()
                            .strokeBorder(SmartDiskTheme.successGradient, lineWidth: 2.5)
                    )

                Image(systemName: outcomeSymbolName)
                    .font(.system(size: 50))
                    .foregroundStyle(outcome == .nothingCleaned ? SmartDiskTheme.amberGradient : SmartDiskTheme.successGradient)
                    .shadow(color: SmartDiskTheme.successStart.opacity(0.45), radius: 12)
            }
            .scaleEffect(badgeAppeared ? 1.0 : 0.72)
            .opacity(badgeAppeared ? 1.0 : 0.0)
            .animation(.spring(response: 0.48, dampingFraction: 0.65), value: badgeAppeared)

            // Main Callout
            VStack(spacing: 8) {
                Text(headline)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                Text(viewModel.formattedCleanedSize)
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(
                        LinearGradient(
                            colors: [SmartDiskTheme.amberGlowStart, SmartDiskTheme.successStart],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                Text(detailText)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            }

            // Optional Partial Failures Disclosure
            if !viewModel.cleanFailures.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showFailureDetails.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(SafetyRating.reviewRecommended.tintColor)
                            Text("\(viewModel.cleanFailures.count) item(s) could not be moved to Bin")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Image(systemName: showFailureDetails ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)

                    if showFailureDetails {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(viewModel.cleanFailures) { failure in
                                    Text("• \(failure.itemName): \(failure.reason)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 64)
                    }
                }
                .padding(10)
                .frame(maxWidth: 480)
                .frostedCard(cornerRadius: 10)
            }

            // Primary & Secondary Action Buttons
            HStack(spacing: 12) {
                Button {
                    viewModel.returnToHome()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "house.fill")
                            .font(.system(size: 13))
                        Text("Done")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 10)
                    .background(
                        Capsule(style: .continuous)
                            .fill(SmartDiskTheme.amberGradient)
                            .shadow(color: SmartDiskTheme.amberGlowEnd.opacity(0.35), radius: 10, y: 3)
                    )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)

                Button {
                    viewModel.openMacOSBin()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Show in Bin")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(
                        Capsule(style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.11) : Color.white.opacity(0.75))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.10),
                                        lineWidth: 1
                                    )
                            )
                    )
                }
                .buttonStyle(.plain)
                .disabled(viewModel.lastCleanWasDryRun || viewModel.cleanedBytes == 0)
                .help(viewModel.lastCleanWasDryRun ? "Nothing was moved to the Bin during a Dry-Run simulation." : "Open the macOS Bin in Finder")

                Button {
                    viewModel.quitApplication()
                } label: {
                    Text("Exit")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
                .help("Quit SmartDisk Cleaner")
            }
            .padding(.top, 6)

            Spacer(minLength: 16)
        }
        .padding(.horizontal, 24)
        .onAppear {
            badgeAppeared = true
        }
    }
}

#Preview {
    ZStack {
        FrostedWindowBackground()
        SummaryView(viewModel: AppStateViewModel.previewFixture(screen: .summary))
    }
    .frame(width: 800, height: 540)
}
