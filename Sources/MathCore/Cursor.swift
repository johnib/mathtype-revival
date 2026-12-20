/// The way from the root slot to a nested slot: for each level, the item index
/// of a template in the parent slot and the slot index inside that template.
/// Empty means the root slot. M1 has only the root slot.
public struct SlotPath: Hashable, Codable, Sendable {
    public struct Step: Hashable, Codable, Sendable {
        public var item: Int
        public var slot: Int
        public init(item: Int, slot: Int) { self.item = item; self.slot = slot }
    }

    public var steps: [Step]

    public init(_ steps: [Step] = []) { self.steps = steps }

    public static let root = SlotPath()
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
