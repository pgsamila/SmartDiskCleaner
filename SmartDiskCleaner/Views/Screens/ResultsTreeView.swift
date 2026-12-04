//
//  ResultsTreeView.swift
//  SmartDiskCleaner
//

import SwiftUI

/// Screen 3: Collapsible hierarchical results tree with tri-state checkboxes,
/// live selected/total byte metrics, quick selection presets, and Move to Trash action.
struct ResultsTreeView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var viewModel: AppStateViewModel

    @State private var isTrashButtonHovered = false

    var body: some View {
        VStack(spacing: 12) {
            // Top Summary & Action Header Bar
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Scan Complete — Review Cleanable Clutter")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            Text("Selected:")
                                .foregroundStyle(.secondary)
                            Text(viewModel.formattedSelectedSize)
                                .fontWeight(.bold)
                                .foregroundStyle(
                                    viewModel.hasSelectedItems
                                        ? SmartDiskTheme.amberAccent
                                        : .secondary
                                )
                                .contentTransition(.numericText())
                        }

                        Text("/")
                            .foregroundStyle(.tertiary)

                        HStack(spacing: 4) {
                            Text("Total:")
                                .foregroundStyle(.secondary)
                            Text(viewModel.formattedTotalDetectedSize)
                                .fontWeight(.semibold)
                                .foregroundStyle(.primary)
                                .contentTransition(.numericText())
                        }

                        if viewModel.isDryRunMode {
                            Text("DRY RUN")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(SmartDiskTheme.amberAccent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(SmartDiskTheme.amberAccent.opacity(0.16))
                                )
                        }
                    }
                    .font(.system(size: 15, design: .rounded))
                    .monospacedDigit()
                }

                Spacer()

                // Prominent Red Action Button: Move to Trash
                Button {
                    viewModel.requestMoveToTrash()
                } label: {
                    HStack(spacing: 7) {
                        Text("Move to Trash")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        Image(systemName: "trash.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(
                                viewModel.hasSelectedItems
                                    ? SmartDiskTheme.dangerGradient
                                    : LinearGradient(
                                        colors: [Color.gray.opacity(0.45), Color.gray.opacity(0.35)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                            )
                            .shadow(
                                color: viewModel.hasSelectedItems
                                    ? SmartDiskTheme.dangerStart.opacity(isTrashButtonHovered ? 0.55 : 0.35)
                                    : .clear,
                                radius: isTrashButtonHovered ? 12 : 8,
                                y: 2
                            )
                    )
                    .scaleEffect(viewModel.hasSelectedItems && isTrashButtonHovered ? 1.02 : 1.0)
                    .animation(.easeOut(duration: 0.14), value: isTrashButtonHovered)
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.hasSelectedItems)
                .onHover { hovering in
                    isTrashButtonHovered = hovering
                }
                .help(viewModel.hasSelectedItems ? "Move selected items safely to macOS Bin" : "Select at least one item to clean")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frostedCard(cornerRadius: 14)
            .animation(.easeOut(duration: 0.2), value: viewModel.totalSelectedBytes)
            .padding(.horizontal, 20)

            // Status banners (cancelled clean, skipped folders)
            if let notice = viewModel.resultsNotice {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.secondary)
                    Text(notice)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 20)
            }

            if viewModel.lastScanReport.hasRestrictedPaths {
                HStack(spacing: 8) {
                    Image(systemName: "lock.trianglebadge.exclamationmark")
                        .foregroundStyle(SafetyRating.reviewRecommended.tintColor)
                    Text("\(viewModel.lastScanReport.restrictedPathCount) folder(s) were skipped because macOS denied access. Grant Full Disk Access for complete results.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                    Button("Open Settings") {
                        viewModel.openFullDiskAccessSettings()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11.5, weight: .medium))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(SafetyRating.reviewRecommended.tintColor.opacity(0.10))
                )
                .padding(.horizontal, 20)
            }

            // Main Tree Content or Empty State
            if viewModel.scannedTree.isEmpty {
                emptyResultsState
            } else {
                List {
                    OutlineGroup(viewModel.scannedTree, children: \.children) { node in
                        CacheNodeRowView(
                            node: node,
                            onToggleSelection: {
                                viewModel.toggleSelection(for: node)
                            },
                            onRevealInFinder: { url in
                                viewModel.revealInFinder(url)
                            }
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 2, leading: 6, bottom: 2, trailing: 6))
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
                .frostedCard(cornerRadius: 14)
                .padding(.horizontal, 20)
            }

            // Bottom Action & Preset Toolbar
            HStack(spacing: 10) {
                Button {
                    viewModel.selectAllSafe()
                } label: {
                    Label("Select All Safe", systemImage: "checkmark.shield")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .disabled(viewModel.scannedTree.isEmpty)

                Button {
                    viewModel.deselectAll()
                } label: {
                    Text("Deselect All")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .disabled(!viewModel.hasSelectedItems)

                Spacer()

                Text(
                    viewModel.selectedItemCount > 0
                        ? "\(viewModel.selectedItemCount) of \(viewModel.detectedItemCount) items selected"
                        : "No items selected"
                )
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()

                Button {
                    viewModel.scanAgain()
                } label: {
                    Label("Scan Again", systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)

                Button {
                    viewModel.returnToHome()
                } label: {
                    Text("Cancel")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .sheet(isPresented: $viewModel.showDeleteConfirmationModal) {
            DeleteConfirmationSheet(
                selectedItems: viewModel.selectedLeafNodes,
                totalSelectedBytes: viewModel.totalSelectedBytes,
                isDryRunMode: viewModel.isDryRunMode,
                onConfirm: {
                    viewModel.confirmMoveToTrash()
                }
            )
        }
    }

    private var emptyResultsState: some View {
        VStack(spacing: 14) {
            Image(systemName: viewModel.lastScanReport.hasRestrictedPaths ? "lock.trianglebadge.exclamationmark" : "sparkles")
                .font(.system(size: 40))
                .foregroundStyle(
                    viewModel.lastScanReport.hasRestrictedPaths
                        ? SmartDiskTheme.amberGradient
                        : SmartDiskTheme.successGradient
                )

            Text(viewModel.lastScanReport.hasRestrictedPaths ? "Nothing Found — Some Folders Were Skipped" : "Your Mac Looks Clean!")
                .font(.system(size: 18, weight: .bold, design: .rounded))

            Text(
                viewModel.lastScanReport.hasRestrictedPaths
                    ? "macOS denied access to \(viewModel.lastScanReport.restrictedPathCount) folder(s). Grant Full Disk Access (then reopen the app) for a complete scan."
                    : "No cleanable caches, stale downloads, or unused apps were detected in the scanned locations."
            )
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 380)

            HStack(spacing: 10) {
                Button("Scan Again") {
                    viewModel.scanAgain()
                }
                .buttonStyle(.borderedProminent)

                Button("Back to Home") {
                    viewModel.returnToHome()
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frostedCard(cornerRadius: 14)
        .padding(.horizontal, 20)
    }
}

#Preview {
    ZStack {
        FrostedWindowBackground()
        ResultsTreeView(viewModel: AppStateViewModel.previewFixture(screen: .resultsTree))
    }
    .frame(width: 800, height: 540)
}
