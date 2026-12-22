// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// The way from the root slot to a nested slot: for each level, the item index
/// of a template in the parent slot and the slot index inside that template.
/// Empty means the root slot.
public struct SlotPath: Hashable, Codable, Sendable {
    public struct Step: Hashable, Codable, Sendable {
        public var item: Int
        public var slot: Int
        public init(item: Int, slot: Int) { self.item = item; self.slot = slot }
    }

    public var steps: [Step]

    public init(_ steps: [Step] = []) { self.steps = steps }

    public static let root = SlotPath()

    public var isRoot: Bool { steps.isEmpty }

    /// The slot that holds the template of the last step, and that template's
    /// item index and the slot index in it. Nil for the root.
    public var parent: (path: SlotPath, item: Int, slot: Int)? {
        guard let last = steps.last else { return nil }
        return (SlotPath(Array(steps.dropLast())), last.item, last.slot)
    }

    public func appending(item: Int, slot: Int) -> SlotPath {
        SlotPath(steps + [Step(item: item, slot: slot)])
    }

    /// True if `self` is `other` or lies inside it.
    public func hasPrefix(_ other: SlotPath) -> Bool {
        steps.count >= other.steps.count && Array(steps.prefix(other.steps.count)) == other.steps
    }
}

/// The insertion point: a slot and a gap index in it (0 ... items.count).
public struct Cursor: Hashable, Sendable {
    public var path: SlotPath
    public var index: Int

    public init(path: SlotPath = .root, index: Int) {
        self.path = path
        self.index = index
    }
}
