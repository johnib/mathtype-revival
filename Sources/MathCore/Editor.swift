/// Edit commands that the keyboard and menus send.
public enum EditCommand: Equatable, Sendable {
    case insert(Unicode.Scalar)
    /// Inserts a character with its own style and size (palette symbols, e.g. ℝ in Extra Math).
    case insertChar(Char)
    /// Inserts a template. With a selection, the selection goes into the first slot.
    case insertTemplate(TemplateKind)
    case deleteBackward, deleteForward
    /// Left / Right walk every insertion point in depth-first order: into a
    /// template's slots and out again.
    case moveLeft, moveRight, moveHome, moveEnd
    /// Up / Down between numerator and denominator, sub and sup, radicand and index.
    case moveUp, moveDown
    /// Tab / Shift+Tab: the end of the next / previous slot in depth-first order (wraps).
    case nextSlot, previousSlot
    /// Shift+Left / Shift+Right: grow or shrink the selection; at a slot edge the
    /// selection grows to the whole template.
    case selectLeft, selectRight
}

/// An equation, the insertion point, an optional selection and the undo history.
/// All edits go through `apply`.
public struct EditorState: Equatable, Sendable {
    public private(set) var equation: Equation
    public private(set) var cursor: Cursor
    /// The fixed end of the selection, in the cursor's slot. Nil: no selection.
    public private(set) var anchor: Int?
    /// Style / size the Style and Size menus set for the next typed characters
    /// (no selection). Nil: they come from the character left of the insertion
    /// point (StyleEditing.swift). A move of the insertion point clears it.
    public internal(set) var typingOverride: TypingAttributes?

    private struct Snapshot: Equatable, Sendable {
        var equation: Equation
        var cursor: Cursor
        var anchor: Int?
    }

    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []
    /// The last edit was typing: the next typed character joins its undo step.
    private var coalescingTyping = false

    /// The cursor starts at the end of the root slot.
    public init(equation: Equation = Equation()) {
        self.equation = equation
        self.cursor = Cursor(index: equation.root.items.count)
    }

    public var currentSlot: Slot { equation.slot(at: cursor.path) ?? equation.root }

    /// The selected range in the cursor's slot, or nil.
    public var selection: Range<Int>? {
        guard let a = anchor, a != cursor.index else { return nil }
        return min(a, cursor.index)..<max(a, cursor.index)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    // MARK: Commands

    /// Applies a command. Returns false when it did nothing (e.g. Backspace at the start).
    @discardableResult
    public mutating func apply(_ command: EditCommand) -> Bool {
        let before = snapshot
        let typing: Bool
        switch command {
        case .insert, .insertChar: typing = true
        default: typing = false
        }
        guard perform(command) else { return false }
        if command.movesInsertionPoint { typingOverride = nil }
        if equation != before.equation {
            if !(typing && coalescingTyping) { undoStack.append(before) }
            redoStack.removeAll()
            coalescingTyping = typing
        } else {
            coalescingTyping = false
        }
        return true
    }

    private var snapshot: Snapshot { Snapshot(equation: equation, cursor: cursor, anchor: anchor) }

    /// Runs `body` on the equation, the insertion point and the selection anchor
    /// as one undo step (style, size and expression edits in StyleEditing.swift).
    /// `body` returns false when it did nothing.
    @discardableResult
    public mutating func edit(_ body: (inout Equation, inout Cursor, inout Int?) -> Bool) -> Bool {
        let before = snapshot
        var eq = equation, c = cursor, a = anchor
        guard body(&eq, &c, &a), eq.slot(at: c.path) != nil else { return false }
        equation = eq
        cursor = c
        anchor = a
        if equation != before.equation {
            undoStack.append(before)
            redoStack.removeAll()
        }
        coalescingTyping = false
        return true
    }

    private mutating func restore(_ s: Snapshot) {
        equation = s.equation
        cursor = s.cursor
        anchor = s.anchor
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let s = undoStack.popLast() else { return false }
        redoStack.append(snapshot)
        restore(s)
        typingOverride = nil
        coalescingTyping = false
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let s = redoStack.popLast() else { return false }
        undoStack.append(snapshot)
        restore(s)
        typingOverride = nil
        coalescingTyping = false
        return true
    }

    private mutating func perform(_ command: EditCommand) -> Bool {
        let count = currentSlot.items.count
        let i = cursor.index
        switch command {
        case .insert(let s):
            return insertChar(typed(s))
        case .insertChar(let c):
            return insertChar(c)
        case .insertTemplate(let kind):
            insertTemplate(kind)
        case .deleteBackward:
            if deleteSelection() { return true }
            guard i > 0 else { return deleteEmptyTemplateAroundCursor() }
            if let t = currentSlot.items[i - 1].template, !t.isAllEmpty {
                // A filled template is selected first; the next Backspace deletes it.
                anchor = i
                cursor.index = i - 1
                return true
            }
            equation.modifySlot(at: cursor.path) { $0.items.remove(at: i - 1) }
            cursor.index -= 1
        case .deleteForward:
            if deleteSelection() { return true }
            guard i < count else { return false }
            if let t = currentSlot.items[i].template, !t.isAllEmpty {
                anchor = i
                cursor.index = i + 1
                return true
            }
            equation.modifySlot(at: cursor.path) { _ = $0.items.remove(at: i) }
        case .moveLeft:
            if let r = selection { anchor = nil; cursor.index = r.lowerBound; return true }
            anchor = nil
            guard let c = step(from: cursor, forward: false) else { return false }
            cursor = c
        case .moveRight:
            if let r = selection { anchor = nil; cursor.index = r.upperBound; return true }
            anchor = nil
            guard let c = step(from: cursor, forward: true) else { return false }
            cursor = c
        case .moveHome:
            let had = selection != nil
            anchor = nil
            guard i != 0 || had else { return false }
            cursor.index = 0
        case .moveEnd:
            let had = selection != nil
            anchor = nil
            guard i != count || had else { return false }
            cursor.index = count
        case .moveUp, .moveDown:
            // Without geometry: the end of the target slot (the view passes the caret x).
            let eq = equation
            return moveVertically(up: command == .moveUp) { eq.slot(at: $0)?.items.count ?? 0 }
        case .nextSlot, .previousSlot:
            return tab(forward: command == .nextSlot)
        case .selectLeft, .selectRight:
            return extendSelection(forward: command == .selectRight)
        }
        return true
    }

    /// Inserts each scalar of `text`. `style` nil is the Math (automatic) style.
    /// Returns true if anything changed.
    @discardableResult
    public mutating func insert(text: String, style: Style? = nil) -> Bool {
        var changed = false
        // Typed text (no style given) takes the typing style and size.
        for s in text.unicodeScalars where apply(style == nil ? .insert(s) : .insertChar(Char(s, style: style))) {
            changed = true
        }
        return changed
    }

    private mutating func insertChar(_ c: Char) -> Bool {
        // The Math style ignores the space bar, like MathType: spacing is automatic.
        if c.style == nil, c.scalar.properties.isWhitespace { return false }
        if c.scalar.properties.generalCategory == .control { return false }
        deleteSelection()
        equation.modifySlot(at: cursor.path) { $0.items.insert(.char(c), at: cursor.index) }
        cursor.index += 1
        return true
    }

    /// Moves the insertion point to `index` in the current slot (clamped).
    public mutating func setCursor(index: Int) {
        anchor = nil
        typingOverride = nil
        coalescingTyping = false
        cursor.index = min(max(index, 0), currentSlot.items.count)
    }

    /// Moves the insertion point to a slot and gap (a click). Returns false if the path does not exist.
    @discardableResult
    public mutating func setCursor(_ c: Cursor) -> Bool {
        guard let slot = equation.slot(at: c.path) else { return false }
        anchor = nil
        typingOverride = nil
        coalescingTyping = false
        cursor = Cursor(path: c.path, index: min(max(c.index, 0), slot.items.count))
        return true
    }

    /// Edit > Select All: the whole top slot. Returns false when it is empty.
    @discardableResult
    public mutating func selectAll() -> Bool {
        guard !equation.root.items.isEmpty else { return false }
        typingOverride = nil
        coalescingTyping = false
        cursor = Cursor(index: equation.root.items.count)
        anchor = 0
        return true
    }

    /// Edit > Cut: removes the selection as one undo step and returns its items (nil: no selection).
    public mutating func cutSelection() -> [Item]? {
        guard let r = selection else { return nil }
        let items = Array(currentSlot.items[r])
        edit { eq, c, a in
            eq.modifySlot(at: c.path) { $0.items.removeSubrange(r) }
            c.index = r.lowerBound
            a = nil
            return true
        }
        return items
    }

    /// Up / Down. `index` picks the gap in the target slot (the view uses the caret x).
    @discardableResult
    public mutating func moveVertically(up: Bool, index: (SlotPath) -> Int) -> Bool {
        var path = cursor.path
        while let p = path.parent {
            if let t = equation.slot(at: p.path)?.items[p.item].template,
               let target = t.kind.verticalNeighbor(of: p.slot, up: up) {
                let dest = p.path.appending(item: p.item, slot: target)
                let count = equation.slot(at: dest)?.items.count ?? 0
                anchor = nil
                typingOverride = nil
                coalescingTyping = false
                cursor = Cursor(path: dest, index: min(max(index(dest), 0), count))
                return true
            }
            path = p.path
        }
        return false
    }

    // MARK: Helpers

    /// Removes the selected items. Returns true if there was a selection.
    @discardableResult
    private mutating func deleteSelection() -> Bool {
        guard let r = selection else { anchor = nil; return false }
        equation.modifySlot(at: cursor.path) { $0.items.removeSubrange(r) }
        cursor.index = r.lowerBound
        anchor = nil
        return true
    }

    /// Backspace at the start of a slot: removes the template if all its slots are empty.
    private mutating func deleteEmptyTemplateAroundCursor() -> Bool {
        guard let p = cursor.path.parent, let t = equation.template(holding: cursor.path), t.isAllEmpty else {
            return false
        }
        equation.modifySlot(at: p.path) { $0.items.remove(at: p.item) }
        cursor = Cursor(path: p.path, index: p.item)
        return true
    }

    private mutating func insertTemplate(_ kind: TemplateKind) {
        let size = currentSlot.size
        var t = Template(kind, in: size)
        let at: Int
        if let r = selection {
            var first = Slot(items: Array(currentSlot.items[r]))
            first.resize(to: t.slots[0].size)
            t.slots[0] = first
            equation.modifySlot(at: cursor.path) { $0.items.removeSubrange(r) }
            at = r.lowerBound
        } else {
            at = cursor.index
        }
        anchor = nil
        equation.modifySlot(at: cursor.path) { $0.items.insert(.template(t), at: at) }
        let base = cursor.path
        if t.slots[0].isEmpty {
            cursor = Cursor(path: base.appending(item: at, slot: 0), index: 0)
        } else if t.slots.count > 1 {
            // MathType: the selection fills the first slot; typing goes on in the next one.
            cursor = Cursor(path: base.appending(item: at, slot: 1), index: 0)
        } else {
            cursor = Cursor(path: base.appending(item: at, slot: 0), index: t.slots[0].items.count)
        }
    }

    /// One step of Left / Right through all insertion points, depth-first.
    func step(from c: Cursor, forward: Bool) -> Cursor? {
        guard let slot = equation.slot(at: c.path) else { return nil }
        if forward {
            if c.index < slot.items.count {
                if slot.items[c.index].template != nil {
                    return Cursor(path: c.path.appending(item: c.index, slot: 0), index: 0)
                }
                return Cursor(path: c.path, index: c.index + 1)
            }
            guard let p = c.path.parent, let t = equation.template(holding: c.path) else { return nil }
            if p.slot + 1 < t.slots.count {
                return Cursor(path: p.path.appending(item: p.item, slot: p.slot + 1), index: 0)
            }
            return Cursor(path: p.path, index: p.item + 1)
        } else {
            if c.index > 0 {
                if let t = slot.items[c.index - 1].template {
                    let last = t.slots.count - 1
                    return Cursor(path: c.path.appending(item: c.index - 1, slot: last),
                                  index: t.slots[last].items.count)
                }
                return Cursor(path: c.path, index: c.index - 1)
            }
            guard let p = c.path.parent, let t = equation.template(holding: c.path) else { return nil }
            if p.slot > 0 {
                return Cursor(path: p.path.appending(item: p.item, slot: p.slot - 1),
                              index: t.slots[p.slot - 1].items.count)
            }
            return Cursor(path: p.path, index: p.item)
        }
    }

    private mutating func tab(forward: Bool) -> Bool {
        let paths = equation.slotPaths
        guard let k = paths.firstIndex(of: cursor.path) else { return false }
        let next = paths[(k + (forward ? 1 : paths.count - 1)) % paths.count]
        let end = equation.slot(at: next)?.items.count ?? 0
        let target = Cursor(path: next, index: end)
        guard target != cursor || anchor != nil else { return false }
        anchor = nil
        cursor = target
        return true
    }

    private mutating func extendSelection(forward: Bool) -> Bool {
        let a = anchor ?? cursor.index
        let focus = cursor.index + (forward ? 1 : -1)
        if (0...currentSlot.items.count).contains(focus) {
            cursor.index = focus
            anchor = a
            return true
        }
        // At the slot edge: select the whole template in the parent slot.
        guard let p = cursor.path.parent else { return false }
        cursor = Cursor(path: p.path, index: forward ? p.item + 1 : p.item)
        anchor = forward ? p.item : p.item + 1
        return true
    }
}
