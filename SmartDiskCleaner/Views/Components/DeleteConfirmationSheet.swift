//
//  DeleteConfirmationSheet.swift
//  SmartDiskCleaner
//

import SwiftUI

/// Native macOS confirmation sheet explaining the exact space to reclaim and guaranteeing
/// that all items are safely moved to the macOS Bin (or simulated in Dry-Run mode).
struct DeleteConfirmationSheet: View {
    @Environment(\.dismiss) private var dismiss

    let selectedItems: [CacheItemNode]
    let totalSelectedBytes: Int64
    let isDryRunMode: Bool
    let onConfirm: () -> Void

    private var reviewOrCautionCount: Int {
        selectedItems.filter { $0.safetyRating != .safeToRebuild }.count
    }

    private var includesSimulatorCleanup: Bool {
        selectedItems.contains { $0.cleaningAction == .deleteUnavailableSimulators }
    }

    private var sortedPreviewItems: [CacheItemNode] {
        Array(selectedItems.sorted { $0.sizeInBytes > $1.sizeInBytes }.prefix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(SmartDiskTheme.dangerGradient.opacity(0.18))
                        .frame(width: 48, height: 48)
                    Image(systemName: "trash.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(SmartDiskTheme.dangerGradient)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(isDryRunMode ? "Simulate Move to Trash?" : "Move Selected Items to Trash?")
                        .font(.system(size: 17, weight: .bold, design: .rounded))

                    Text("Reclaim \(ByteSizeFormatter.string(fromByteCount: totalSelectedBytes)) across \(selectedItems.count) item\(selectedItems.count == 1 ? "" : "s").")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            // Dry-Run safeguard banner
            if isDryRunMode {
                HStack(spacing: 10) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(SmartDiskTheme.amberAccent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Antigravity Dry-Run Mode is Active")
                            .font(.system(size: 12, weight: .semibold))
                        Text("No real files on your Mac will be modified or deleted. Removal will be safely simulated and logged.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(SmartDiskTheme.amberAccent.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(SmartDiskTheme.amberAccent.opacity(0.35), lineWidth: 1)
                        )
                )
            }

            // macOS Bin safety guarantee
            HStack(spacing: 10) {
                Image(systemName: "arrow.uturn.backward.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(SafetyRating.safeToRebuild.tintColor)
                Text("Files are safely moved to the macOS Bin using native Trash APIs — never permanently wiped with `rm -rf`. You can restore them anytime from Finder's Bin.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frostedCard(cornerRadius: 10)

            // Honest disclosure: simctl removal is not a Bin operation
            if includesSimulatorCleanup {
                HStack(spacing: 8) {
                    Image(systemName: "iphone.gen3.slash")
                        .font(.system(size: 12))
                        .foregroundStyle(SafetyRating.reviewRecommended.tintColor)
                    Text("Unavailable Xcode simulators are removed by Xcode's `simctl` tool and cannot be restored from the Bin. They are already unusable.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Extra gentle note if user included Review/Caution items
            if reviewOrCautionCount > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(SafetyRating.reviewRecommended.tintColor)
                    Text("Includes \(reviewOrCautionCount) item\(reviewOrCautionCount == 1 ? "" : "s") marked Review Recommended or Caution.")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            // Top items preview
            VStack(alignment: .leading, spacing: 6) {
                Text("Largest Selected Items")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                VStack(spacing: 5) {
                    ForEach(sortedPreviewItems) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.category.iconName)
                                .font(.system(size: 11))
                                .foregroundStyle(item.category.accentColor)
                                .frame(width: 16)

                            Text(item.name)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.middle)

                            Spacer()

                            Text(ByteSizeFormatter.string(fromByteCount: item.sizeInBytes))
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    if selectedItems.count > sortedPreviewItems.count {
                        Text("+ \(selectedItems.count - sortedPreviewItems.count) more selected item(s)")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 2)
                    }
                }
                .padding(10)
                .frostedCard(cornerRadius: 10)
            }

            Divider()

            // Action buttons
            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    onConfirm()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash.fill")
                        Text(isDryRunMode ? "Run Dry-Run Clean" : "Move to Trash")
                            .fontWeight(.semibold)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .foregroundStyle(.white)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(SmartDiskTheme.dangerGradient)
                    )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 470)
    }
}

#Preview {
    let vm = AppStateViewModel.previewFixture()
    DeleteConfirmationSheet(
        selectedItems: vm.selectedLeafNodes,
        totalSelectedBytes: vm.totalSelectedBytes,
        isDryRunMode: true,
        onConfirm: {}
    )
}
