//
//  CacheItemNode.swift
//  SmartDiskCleaner
//

import Foundation
import Observation

/// Describes how `TrashManagerService` removes a selected `CacheItemNode`.
nonisolated enum CleaningAction: String, Codable, Sendable, Equatable {
    /// Moves the node's `url` to the macOS Bin using `FileManager.default.trashItem(at:resultingItemURL:)`.
    case trashFile
    /// Removes unavailable Xcode CoreSimulator runtimes/devices via `xcrun simctl delete unavailable`.
    case deleteUnavailableSimulators
}

/// Tri-state checkbox status for hierarchical tree selection.
nonisolated enum NodeSelectionState: Equatable, Sendable {
    case unchecked
    case indeterminate
    case checked
}

/// Sendable value snapshot produced by background scanner actors and hydrated on `@MainActor`.
nonisolated struct ScannedNodeData: Identifiable, Sendable {
    let id: UUID
    let name: String
    let url: URL
    let sizeInBytes: Int64
    let category: ScanCategory
    let safetyRating: SafetyRating
    let isSelected: Bool
    let detailNote: String?
    let cleaningAction: CleaningAction
    let children: [ScannedNodeData]?

    init(
        id: UUID = UUID(),
        name: String,
        url: URL,
        sizeInBytes: Int64,
        category: ScanCategory,
        safetyRating: SafetyRating,
        isSelected: Bool = false,
        detailNote: String? = nil,
        cleaningAction: CleaningAction = .trashFile,
        children: [ScannedNodeData]? = nil
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.sizeInBytes = sizeInBytes
        self.category = category
        self.safetyRating = safetyRating
        self.isSelected = isSelected
        self.detailNote = detailNote
        self.cleaningAction = cleaningAction
        self.children = children
    }

    var totalBytes: Int64 {
        if let children, !children.isEmpty {
            return children.reduce(0) { $0 + $1.totalBytes }
        }
        return sizeInBytes
    }
}

/// Sendable payload passed from `@MainActor` UI models to `TrashManagerService`.
nonisolated struct TrashTargetItem: Identifiable, Sendable {
    let id: UUID
    let name: String
    let url: URL
    let sizeInBytes: Int64
    let category: ScanCategory
    let cleaningAction: CleaningAction
}

/// Observable hierarchical model representing a cleanable folder, file, app, or category group.
@MainActor
@Observable
final class CacheItemNode: Identifiable {
    let id: UUID
    let name: String
    let url: URL
    let sizeInBytes: Int64
    let category: ScanCategory
    let safetyRating: SafetyRating
    var isSelected: Bool
    let detailNote: String?
    let cleaningAction: CleaningAction
    var children: [CacheItemNode]?

    @ObservationIgnored
    weak var parent: CacheItemNode?

    init(
        id: UUID = UUID(),
        name: String,
        url: URL,
        sizeInBytes: Int64,
        category: ScanCategory,
        safetyRating: SafetyRating,
        isSelected: Bool = false,
        detailNote: String? = nil,
        cleaningAction: CleaningAction = .trashFile,
        children: [CacheItemNode]? = nil
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.sizeInBytes = sizeInBytes
        self.category = category
        self.safetyRating = safetyRating
        self.isSelected = isSelected
        self.detailNote = detailNote
        self.cleaningAction = cleaningAction
        self.children = children

        if let children {
            for child in children {
                child.parent = self
            }
            self.syncSelectionFlagFromChildren()
        }
    }

    convenience init(from snapshot: ScannedNodeData) {
        let hydratedChildren = snapshot.children?.map { CacheItemNode(from: $0) }
        self.init(
            id: snapshot.id,
            name: snapshot.name,
            url: snapshot.url,
            sizeInBytes: snapshot.sizeInBytes,
            category: snapshot.category,
            safetyRating: snapshot.safetyRating,
            isSelected: snapshot.isSelected,
            detailNote: snapshot.detailNote,
            cleaningAction: snapshot.cleaningAction,
            children: hydratedChildren
        )
    }

    /// True if this node has nested child items.
    var isContainer: Bool {
        if let children, !children.isEmpty {
            return true
        }
        return false
    }

    /// Recursive total size in bytes across all descendants (or own size if leaf).
    var recursiveSizeInBytes: Int64 {
        if let children, !children.isEmpty {
            return children.reduce(0) { $0 + $1.recursiveSizeInBytes }
        }
        return sizeInBytes
    }

    /// Recursive selected size in bytes across all checked leaf descendants.
    var recursiveSelectedBytes: Int64 {
        if let children, !children.isEmpty {
            return children.reduce(0) { $0 + $1.recursiveSelectedBytes }
        }
        return isSelected ? sizeInBytes : 0
    }

    /// Count of all leaf items under this node (1 if leaf).
    var leafCount: Int {
        if let children, !children.isEmpty {
            return children.reduce(0) { $0 + $1.leafCount }
        }
        return 1
    }

    /// Count of selected leaf items under this node.
    var selectedLeafCount: Int {
        if let children, !children.isEmpty {
            return children.reduce(0) { $0 + $1.selectedLeafCount }
        }
        return isSelected ? 1 : 0
    }

    /// Computed tri-state selection reflecting children automatically.
    var selectionState: NodeSelectionState {
        guard let children, !children.isEmpty else {
            return isSelected ? .checked : .unchecked
        }
        let childStates = children.map(\.selectionState)
        if childStates.allSatisfy({ $0 == .checked }) {
            return .checked
        }
        if childStates.allSatisfy({ $0 == .unchecked }) {
            return .unchecked
        }
        return .indeterminate
    }

    /// Worst-case safety rating across children for container badges.
    var effectiveSafetyRating: SafetyRating {
        guard let children, !children.isEmpty else {
            return safetyRating
        }
        return children.map(\.effectiveSafetyRating).max() ?? safetyRating
    }

    /// Toggles selection: checked -> unchecked; unchecked or indeterminate -> checked.
    func toggleSelection() {
        let shouldSelect = selectionState != .checked
        setSelectedRecursively(shouldSelect)
    }

    /// Recursively sets selection on self and all descendants, then updates ancestors.
    func setSelectedRecursively(_ selected: Bool) {
        self.isSelected = selected
        if let children {
            for child in children {
                child.propagateSelectionDown(selected)
            }
        }
        parent?.propagateSelectionUp()
    }

    /// Selects only leaf items rated `.safeToRebuild` and deselects others.
    func selectOnlySafeRecursively() {
        if let children, !children.isEmpty {
            for child in children {
                child.selectOnlySafeRecursively()
            }
            syncSelectionFlagFromChildren()
        } else {
            self.isSelected = (safetyRating == .safeToRebuild)
        }
    }

    /// Collects all selected leaf nodes to be handed to `TrashManagerService`.
    func collectSelectedLeafNodes() -> [CacheItemNode] {
        if let children, !children.isEmpty {
            return children.flatMap { $0.collectSelectedLeafNodes() }
        }
        return isSelected ? [self] : []
    }

    /// Converts this leaf node to a `Sendable` target descriptor for `TrashManagerService`.
    func makeTrashTarget() -> TrashTargetItem {
        TrashTargetItem(
            id: id,
            name: name,
            url: url,
            sizeInBytes: sizeInBytes,
            category: category,
            cleaningAction: cleaningAction
        )
    }

    /// Prunes cleaned leaf IDs from the tree, removing any branch that becomes empty.
    /// Returns `true` if this node itself should be removed.
    @discardableResult
    func pruneNodes(matching removedIDs: Set<UUID>) -> Bool {
        if removedIDs.contains(id) {
            return true
        }
        guard var currentChildren = children, !currentChildren.isEmpty else {
            return false
        }
        currentChildren.removeAll { $0.pruneNodes(matching: removedIDs) }
        if currentChildren.isEmpty {
            self.children = nil
            return true
        }
        self.children = currentChildren
        syncSelectionFlagFromChildren()
        return false
    }

    var formattedDisplayPath: String {
        if cleaningAction == .deleteUnavailableSimulators {
            return "CoreSimulator • xcrun simctl delete unavailable"
        }
        return AppConfig.displayPath(for: url)
    }

    private func propagateSelectionDown(_ selected: Bool) {
        self.isSelected = selected
        if let children {
            for child in children {
                child.propagateSelectionDown(selected)
            }
        }
    }

    private func propagateSelectionUp() {
        syncSelectionFlagFromChildren()
        parent?.propagateSelectionUp()
    }

    private func syncSelectionFlagFromChildren() {
        guard let children, !children.isEmpty else { return }
        self.isSelected = children.allSatisfy { $0.selectionState == .checked }
    }
}

/// Consistent human-readable byte formatting across the app (macOS Finder-style decimal units).
nonisolated enum ByteSizeFormatter {
    static func string(fromByteCount bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        formatter.countStyle = .file
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: max(0, bytes))
    }
}
