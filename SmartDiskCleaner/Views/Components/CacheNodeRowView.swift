//
//  CacheNodeRowView.swift
//  SmartDiskCleaner
//

import AppKit
import SwiftUI

/// Single row inside Screen 3's nested `OutlineGroup` with tri-state checkbox,
/// SF Symbol category icon, safety badge, and size pill.
struct CacheNodeRowView: View {
    @Environment(\.colorScheme) private var colorScheme

    let node: CacheItemNode
    let onToggleSelection: () -> Void
    let onRevealInFinder: (URL) -> Void

    @State private var isHovered = false

    private var selectionState: NodeSelectionState {
        node.selectionState
    }

    private var isContainer: Bool {
        node.isContainer
    }

    var body: some View {
        HStack(spacing: 10) {
            // Interactive tri-state checkbox matching Screen 3 design
            Button(action: onToggleSelection) {
                TriStateCheckboxIcon(state: selectionState)
            }
            .buttonStyle(.plain)
            .help(selectionState == .checked ? "Deselect item" : "Select item for Trash")

            // Category / folder SF Symbol icon
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(node.category.accentColor.opacity(colorScheme == .dark ? 0.20 : 0.14))
                    .frame(width: 24, height: 24)

                Image(systemName: iconSymbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(node.category.accentColor)
            }

            // Item name + subtitle / path
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(node.name)
                        .font(.system(size: isContainer ? 13 : 12.5, weight: isContainer ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if !isContainer || node.parent == nil {
                        SafetyBadgePill(rating: node.effectiveSafetyRating)
                    }
                }

                if let subtitleText {
                    Text(subtitleText)
                        .font(.system(size: 10.5, design: isContainer ? .default : .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            // Quick Reveal in Finder button on hover for real filesystem items
            if isHovered && node.cleaningAction == .trashFile && FileManager.default.fileExists(atPath: node.url.path) {
                Button {
                    onRevealInFinder(node.url)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Reveal in Finder")
                .transition(.opacity)
            }

            // Warm amber size pill
            Text(ByteSizeFormatter.string(fromByteCount: node.recursiveSizeInBytes))
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(sizePillForeground)
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(sizePillBackground)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(sizePillBorder, lineWidth: 0.75)
                        )
                )
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(rowBackgroundColor)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            Button(selectionState == .checked ? "Deselect" : "Select") {
                onToggleSelection()
            }

            if node.cleaningAction == .trashFile && FileManager.default.fileExists(atPath: node.url.path) {
                Button("Reveal in Finder") {
                    onRevealInFinder(node.url)
                }
            }

            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(node.formattedDisplayPath, forType: .string)
            }
        }
    }

    private var iconSymbolName: String {
        if node.parent == nil && isContainer {
            return node.category.groupIconName
        }
        if isContainer {
            return "folder.fill"
        }
        if node.cleaningAction == .deleteUnavailableSimulators {
            return "iphone.gen3.slash"
        }
        return node.category.iconName
    }

    private var subtitleText: String? {
        if let note = node.detailNote, !note.isEmpty {
            return note
        }
        if !isContainer {
            return node.formattedDisplayPath
        }
        let count = node.leafCount
        return "\(count) item\(count == 1 ? "" : "s")"
    }

    private var rowBackgroundColor: Color {
        if selectionState != .unchecked && node.parent == nil {
            return SmartDiskTheme.amberAccent.opacity(colorScheme == .dark ? 0.14 : 0.10)
        }
        if isHovered {
            return colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04)
        }
        return .clear
    }

    private var sizePillForeground: Color {
        if selectionState != .unchecked {
            return colorScheme == .dark
                ? Color(red: 1.0, green: 0.86, blue: 0.62)
                : Color(red: 0.56, green: 0.30, blue: 0.04)
        }
        return .secondary
    }

    private var sizePillBackground: Color {
        if selectionState != .unchecked {
            return SmartDiskTheme.amberAccent.opacity(colorScheme == .dark ? 0.24 : 0.18)
        }
        return colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.05)
    }

    private var sizePillBorder: Color {
        if selectionState != .unchecked {
            return SmartDiskTheme.amberAccent.opacity(0.45)
        }
        return colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
    }
}

/// Custom warm amber tri-state checkbox icon matching macOS ergonomics and Screen 3 mockups.
struct TriStateCheckboxIcon: View {
    @Environment(\.colorScheme) private var colorScheme
    let state: NodeSelectionState

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(fillColor)
                .frame(width: 17, height: 17)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 1.2)
                )

            switch state {
            case .unchecked:
                EmptyView()
            case .indeterminate:
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            case .checked:
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .animation(.easeOut(duration: 0.14), value: state)
    }

    private var fillColor: Color {
        switch state {
        case .unchecked:
            return colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)
        case .indeterminate, .checked:
            return SmartDiskTheme.amberAccent
        }
    }

    private var borderColor: Color {
        switch state {
        case .unchecked:
            return colorScheme == .dark ? Color.white.opacity(0.24) : Color.black.opacity(0.22)
        case .indeterminate, .checked:
            return SmartDiskTheme.amberGlowStart.opacity(0.85)
        }
    }
}

/// Compact badge conveying whether an item is safe to rebuild or warrants review.
struct SafetyBadgePill: View {
    let rating: SafetyRating

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: rating.iconName)
                .font(.system(size: 9, weight: .semibold))
            Text(rating.shortLabel)
                .font(.system(size: 9.5, weight: .semibold))
        }
        .foregroundStyle(rating.tintColor)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            Capsule(style: .continuous)
                .fill(rating.tintColor.opacity(0.14))
        )
        .help("\(rating.displayName): \(rating.explanation)")
    }
}
