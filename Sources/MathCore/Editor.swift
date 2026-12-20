/// Edit commands that the keyboard and menus send.
public enum EditCommand: Equatable, Sendable {
    case insert(Unicode.Scalar)
    case deleteBackward, deleteForward
    case moveLeft, moveRight, moveHome, moveEnd
}

/// An equation plus the insertion point. All edits go through `apply`.
public struct EditorState: Equatable, Sendable {
    public private(set) var equation: Equation
    public private(set) var cursor: Cursor

    /// The cursor starts at the end of the root slot.
    public init(equation: Equation = Equation()) {
        self.equation = equation
        self.cursor = Cursor(index: equation.root.items.count)
    }

    public var currentSlot: Slot { equation.slot(at: cursor.path) ?? equation.root }

    /// Applies a command. Returns false when it did nothing (e.g. Backspace at the start).
    @discardableResult
    public mutating func apply(_ command: EditCommand) -> Bool {
        let count = currentSlot.items.count
        let i = cursor.index
        switch command {
        case .insert(let s):
            // The Math style ignores the space bar, like MathType: spacing is automatic.
            if s.properties.isWhitespace || s.properties.generalCategory == .control { return false }
            equation.modifySlot(at: cursor.path) { $0.items.insert(.char(Char(s)), at: i) }
            cursor.index += 1
        case .deleteBackward:
            guard i > 0 else { return false }
            equation.modifySlot(at: cursor.path) { $0.items.remove(at: i - 1) }
            cursor.index -= 1
        case .deleteForward:
            guard i < count else { return false }
            equation.modifySlot(at: cursor.path) { _ = $0.items.remove(at: i) }
        case .moveLeft:
            guard i > 0 else { return false }
            cursor.index -= 1
        case .moveRight:
            guard i < count else { return false }
            cursor.index += 1
        case .moveHome:
            guard i != 0 else { return false }
            cursor.index = 0
        case .moveEnd:
            guard i != count else { return false }
            cursor.index = count
        }
        return true
    }

    /// Inserts each scalar of `text`. Returns true if anything changed.
    @discardableResult
    public mutating func insert(text: String) -> Bool {
        var changed = false
        for s in text.unicodeScalars where apply(.insert(s)) { changed = true }
        return changed
    }

    /// Moves the insertion point to `index` in the current slot (clamped).
    public mutating func setCursor(index: Int) {
        cursor.index = min(max(index, 0), currentSlot.items.count)
    }
}
