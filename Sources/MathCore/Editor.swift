// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// Edit commands that the keyboard and menus send.
public enum EditCommand: Equatable, Sendable {
    case insert(Unicode.Scalar)
    /// Inserts a character with its own style and size (palette symbols, e.g. ℝ in Extra Math).
    case insertChar(Char)
    /// Inserts a template. With a selection, the selection goes into the first slot.
    case insertTemplate(TemplateKind)
    case deleteBackward, deleteForward
    /// Left / Right walk every insertion point in depth-first order: into a
    /// template's slots (left to right on screen, `TemplateKind.arrowOrder`) and out again.
    case moveLeft, moveRight, moveHome, moveEnd
    /// Up / Down between numerator and denominator, sub and sup, radicand and index.
    case moveUp, moveDown
    /// Tab / Shift+Tab: the end of the next / previous slot of the current template; from
    /// its last / first slot, just after / before the template; from the top slot, around to
    /// the first / last slot (see `tab(forward:)`).
    case nextSlot, previousSlot
    /// Shift+Left / Shift+Right: grow or shrink the selection; at a slot edge the
    /// selection grows to the whole template.
    case selectLeft, selectRight
    /// Shift+Up / Shift+Down: the insertion point moves as with Up / Down, and what it passes is selected (#500).
    case selectUp, selectDown
    /// Shift+Home / Shift+End.
    case selectHome, selectEnd
    /// Cmd+Shift+S: all of the slot with the insertion point (M5 "Selecting a Slot").
    case selectSlot
    /// Cmd+Shift+Left / Right: as Left / Right, but over a template, not into it (M5 p.17).
    case skipLeft, skipRight
    /// Option+Left / Right and with Shift: over a run of letters, a number, or one other item. At a slot
    /// edge as Left / Right.
    case moveWordLeft, moveWordRight, selectWordLeft, selectWordRight
    /// Option+Delete, Option+Forward Delete; Cmd+Delete: back to the start of the slot. At a slot edge, and next to
    /// a template, as Delete.
    case deleteWordBackward, deleteWordForward, deleteToSlotStart
    /// Return: a new line. In a pile line it splits the line; elsewhere the slot becomes a pile.
    case newLine
    /// Adds a mark to the character left of the insertion point (or to each selected character).
    case embellish(Embellishment)
    /// Removes all marks from the character left of the insertion point (or the selected ones).
    case removeEmbellishments
    /// Format > Matrix: edits the innermost matrix around the insertion point.
    case matrix(MatrixEdit)
    /// Change Matrix: sets the size of the innermost matrix (cells are kept top-left).
    case resizeMatrix(rows: Int, columns: Int)
    /// Format > Align: the innermost pile's lines, or the column of the matrix cell.
    case align(HAlignment)
    /// Format > Align At Top / Center / Bottom: the innermost pile or matrix (#164).
    case verticalAlign(VAlignment)
    /// Matrix dialog, Row alignment: every row of the innermost matrix (#164).
    case setRowAlignment(RowAlignment)
    /// Cmd+arrows: moves the selected items by (dx, dy) points, y up (#219).
    case nudge(dx: Double, dy: Double)
    /// Format > Reset Nudge: removes the nudges in the selection (#219).
    case resetNudge
    /// Format > Line Spacing…: the pile line around the insertion point, in percent of Full
    /// (nil: Define Spacing's line spacing) (#219).
    case setLineSpacing(Double?)
    /// Format > Fence Alignment…: the fence around the insertion point or selected (#219).
    case setFenceAlignment(FenceAlignment)
    /// Cmd+Shift+A: the next fence alignment (#219).
    case rotateFenceAlignment
    /// Format > Inline Equation (#219).
    case setInline(Bool)
}

/// Format > Matrix commands (docs/reference/mathtype6-mac-ui.md section 4).
public enum MatrixEdit: String, CaseIterable, Sendable {
    case addRowAbove, addRowBelow, addColumnLeft, addColumnRight, deleteRow, deleteColumn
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
    /// The color that the user picked for new text (Format > Color with no selection, the default color of new
    /// equations). It stays until the user picks another one: not a click, an undo or a new slot ends it (#504). Nil: none
    /// was picked, new text gets the color around it. Black is `.some(nil)`.
    public internal(set) var pickedColor: EquationColor??
    /// Fence Alignment for new fence templates (Fence Alignment dialog, #219).
    public var fenceDefaults = FenceDefaults()

    private struct Snapshot: Equatable, Sendable {
        var equation: Equation
        var cursor: Cursor
        var anchor: Int?
        /// The look to go back to with it. Nil: the step did not change the look (#525).
        var look: EquationLook?
        /// The dialog that changed the look (#637).
        var dialog: Int?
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
        let saved = self
        guard perform(command) else { return false }
        settle()
        // An edit past a decode limit is refused, so the equation can always be edited again (#73).
        if equation != before.equation, !EquationCodec.fits(equation) {
            self = saved
            return false
        }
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
        guard eq == before.equation || EquationCodec.fits(eq) else { return false } // #73
        equation = eq
        cursor = c
        anchor = a
        settle()
        if equation != before.equation {
            undoStack.append(before)
            redoStack.removeAll()
        }
        coalescingTyping = false
        return true
    }

    /// Runs several edits as one undo step (#506). When `body` returns false, nothing changed.
    @discardableResult
    public mutating func asOneStep(_ body: (inout EditorState) -> Bool) -> Bool {
        let before = self
        guard body(&self) else { self = before; return false }
        undoStack = before.undoStack
        if equation != before.equation { undoStack.append(before.snapshot) }
        coalescingTyping = false
        return true
    }

    private mutating func restore(_ s: Snapshot) {
        equation = s.equation
        cursor = s.cursor
        anchor = s.anchor
    }

    /// The whole equation becomes `new`, as one undo step that also changed the look, which was `look` (a paste into an
    /// empty editor, #515, #525). The caller sets the new look.
    @discardableResult
    public mutating func replace(with new: Equation, look: EquationLook) -> Bool {
        let before = equation
        guard edit({ eq, c, anchor in
            eq.root.items = new.root.items
            eq.isInline = new.isInline
            c = Cursor(index: eq.root.items.count)
            anchor = nil
            return true
        }) else { return false }
        if equation != before { undoStack[undoStack.count - 1].look = look }
        return true
    }

    /// The look of the equation, which the caller keeps, is `new` now and was `old`: a step of its own (#637). All that
    /// one `dialog` changes, with nothing between, is one step, and none when it is `old` again.
    public mutating func lookChanged(from old: EquationLook, to new: EquationLook, in dialog: Int? = nil) {
        redoStack.removeAll()
        coalescingTyping = false
        if let dialog, let last = undoStack.last, last.dialog == dialog {
            if last.look == new { undoStack.removeLast() }
            return
        }
        var step = snapshot
        step.look = old
        step.dialog = dialog
        undoStack.append(step)
    }

    @discardableResult
    public mutating func undo() -> Bool {
        var look = EquationLook()
        return undo(look: &look)
    }

    /// `look`: the look now. It changes when the step had changed it (#525).
    @discardableResult
    public mutating func undo(look: inout EquationLook) -> Bool {
        guard let s = undoStack.popLast() else { return false }
        redoStack.append(leaving(for: s, look: &look))
        restore(s)
        typingOverride = nil
        coalescingTyping = false
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        var look = EquationLook()
        return redo(look: &look)
    }

    @discardableResult
    public mutating func redo(look: inout EquationLook) -> Bool {
        guard let s = redoStack.popLast() else { return false }
        undoStack.append(leaving(for: s, look: &look))
        restore(s)
        typingOverride = nil
        coalescingTyping = false
        return true
    }

    /// The snapshot of now, for the way back from `s`. With a look in `s`, that one is the look from now on.
    private func leaving(for s: Snapshot, look: inout EquationLook) -> Snapshot {
        var now = snapshot
        if let old = s.look {
            now.look = look
            look = old
        }
        return now
    }

    private mutating func perform(_ command: EditCommand) -> Bool {
        let count = currentSlot.items.count
        let i = cursor.index
        switch command {
        case .insert(let s):
            let c = typedPrime(typed(s))
            return insertPrime(c) || insertChar(c)
        case .insertChar(let c):
            return insertChar(inTypingColorAndSize(c))
        case .insertTemplate(let kind):
            insertTemplate(kind)
        case .deleteBackward:
            if deleteSelection() { return true }
            guard i > 0 else { return joinPileLine() || deleteEmptyTemplateAroundCursor() }
            if let t = currentSlot.items[i - 1].template, !t.isAllEmpty {
                // A filled template is selected first; the next Backspace deletes it.
                anchor = i
                cursor.index = i - 1
                return true
            }
            // One prime at a time, each way it came (#602).
            if case .char(var c) = currentSlot.items[i - 1], Embellishment.removePrime(from: &c.embellishments) {
                equation.modifySlot(at: cursor.path) { $0.items[i - 1] = .char(c) }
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
        case .selectUp, .selectDown:
            let eq = equation
            return selectVertically(up: command == .selectUp) { eq.slot(at: $0)?.items.count ?? 0 }
        case .selectHome, .selectEnd:
            let edge = Cursor(path: cursor.path, index: command == .selectHome ? 0 : count)
            guard edge != cursor else { return false }
            return select(from: selectionStart, to: edge)
        case .selectSlot:
            return count > 0 && select(from: Cursor(path: cursor.path, index: 0), to: Cursor(path: cursor.path, index: count))
        case .skipLeft, .skipRight, .moveWordLeft, .moveWordRight:
            let forward = command == .skipRight || command == .moveWordRight
            let r = selection
            anchor = nil
            if let r { cursor.index = forward ? r.upperBound : r.lowerBound; return true }
            let isWord = command == .moveWordLeft || command == .moveWordRight
            guard let c = isWord ? wordStep(forward: forward) : itemStep(forward: forward) else { return false }
            cursor = c
        case .selectWordLeft, .selectWordRight:
            let forward = command == .selectWordRight
            guard let i = wordEdge(forward: forward) else { return extendSelection(forward: forward) }
            return select(from: selectionStart, to: Cursor(path: cursor.path, index: i))
        case .deleteWordBackward, .deleteWordForward, .deleteToSlotStart:
            if deleteSelection() { return true }
            let forward = command == .deleteWordForward
            guard let edge = command == .deleteToSlotStart ? (i > 0 ? 0 : nil) : wordEdge(forward: forward),
                  command == .deleteToSlotStart || currentSlot.items[min(i, edge)..<max(i, edge)].allSatisfy({ $0.char != nil })
            else { return self.perform(forward ? .deleteForward : .deleteBackward) }
            equation.modifySlot(at: cursor.path) { $0.items.removeSubrange(min(i, edge)..<max(i, edge)) }
            cursor.index = min(i, edge)
        case .newLine:
            return newLine()
        case .embellish(let e):
            return embellish { $0.append(e) }
        case .removeEmbellishments:
            return embellish { $0.removeAll() }
        case .matrix(let edit):
            return editMatrix(edit)
        case .resizeMatrix(let r, let c):
            return resizeMatrix(rows: r, columns: c)
        case .align(let a):
            return align(a)
        case .verticalAlign(let v):
            return verticalAlign(v)
        case .nudge(let dx, let dy):
            guard let r = selection else { return false }
            equation.modifySlot(at: cursor.path) { slot in
                for i in r {
                    switch slot.items[i] {
                    case .char(var c):
                        c.nudge = Nudge.normalized(Nudge(dx: (c.nudge?.dx ?? 0) + dx, dy: (c.nudge?.dy ?? 0) + dy))
                        slot.items[i] = .char(c)
                    case .template(var t):
                        t.nudge = Nudge.normalized(Nudge(dx: (t.nudge?.dx ?? 0) + dx, dy: (t.nudge?.dy ?? 0) + dy))
                        slot.items[i] = .template(t)
                    }
                }
            }
        case .resetNudge:
            guard let r = selection else { return false }
            let before = equation
            equation.modifySlot(at: cursor.path) { slot in
                slot.items.replaceSubrange(r, with: Slot(items: Array(slot.items[r])).withoutNudges().items)
            }
            return equation != before
        case .setLineSpacing(let v):
            // The innermost pile line holding the insertion point, also from inside a template in it.
            var path = cursor.path
            while let p = path.parent, equation.template(holding: path)?.kind != .pile { path = p.path }
            guard equation.template(holding: path)?.kind == .pile else { return false }
            guard equation.slot(at: path)?.lineSpacing != v else { return false }
            equation.modifySlot(at: path) { $0.lineSpacing = v }
        case .setFenceAlignment(let a):
            return setFenceAlignment { _ in a }
        case .rotateFenceAlignment:
            return setFenceAlignment { ($0 ?? .axis).next }
        case .setInline(let inline):
            guard equation.isInline != inline else { return false }
            equation.isInline = inline
        case .setRowAlignment(let r):
            guard let m = cursorMatrixCell, case .matrix(let rows, _) = m.template.kind else { return false }
            var t = m.template
            let all = r == .baseline ? [] : Array(repeating: r, count: rows)
            guard (0..<rows).map({ t.rowAlignment($0) }) != (0..<rows).map({ _ in r }) else { return false }
            t.rowAlignments = all
            equation.modifySlot(at: m.path) { $0.items[m.item] = .template(t) }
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

    /// `c`, or the prime that it is after what is before it: a curly ’ (#604).
    private func typedPrime(_ c: Char) -> Char {
        guard Char.curlyPrimes[c.scalar] != nil else { return c }
        let before = currentSlot.items[..<(selection?.lowerBound ?? cursor.index)]
        guard var p = Slot(items: before + [.char(c)]).withCurlyPrimes().items.last?.char, p.primeCount > 0 else { return c }
        p.style = nil
        return p
    }

    /// A typed prime goes on the letter before it, as from the palette and from TeX (#602). False: it is not one, or there
    /// is no letter for it.
    private mutating func insertPrime(_ p: Char) -> Bool {
        let i = selection?.lowerBound ?? cursor.index
        guard p.primeCount > 0, i > 0, case .char(var c) = currentSlot.items[i - 1], c.takes(prime: p) else { return false }
        c.add(prime: p)
        deleteSelection()
        equation.modifySlot(at: cursor.path) { $0.items[i - 1] = .char(c) }
        return true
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
        settle()
    }

    /// Moves the insertion point to a slot and gap (a click). Returns false if the path does not exist.
    @discardableResult
    public mutating func setCursor(_ c: Cursor) -> Bool {
        guard let slot = equation.slot(at: c.path) else { return false }
        anchor = nil
        typingOverride = nil
        coalescingTyping = false
        cursor = Cursor(path: c.path, index: min(max(c.index, 0), slot.items.count))
        settle()
        return true
    }

    /// The fixed end of the selection, or the insertion point: what Shift extends from.
    public var selectionStart: Cursor { Cursor(path: cursor.path, index: anchor ?? cursor.index) }

    /// Selects what is between two insertion points, a drag from `a` to `b` (#500). Points in different slots:
    /// the selection is in the innermost slot around both, and a template that holds one of them is in it as a
    /// whole, as with Shift+arrow. The insertion point goes to the end near `b`. Returns false if a path does not exist.
    @discardableResult
    public mutating func select(from a: Cursor, to b: Cursor) -> Bool {
        guard equation.slot(at: a.path) != nil, equation.slot(at: b.path) != nil else { return false }
        let common = zip(a.path.steps, b.path.steps).prefix { $0 == $1 }.count
        let path = SlotPath(Array(a.path.steps.prefix(common)))
        let count = equation.slot(at: path)?.items.count ?? 0
        /// The gaps on both sides of `c` in the common slot: the same one, or those around its template.
        func gaps(_ c: Cursor) -> (Int, Int) {
            guard c.path.steps.count > common else { let i = min(max(c.index, 0), count); return (i, i) }
            return (c.path.steps[common].item, c.path.steps[common].item + 1)
        }
        let from = gaps(a), to = gaps(b)
        let low = min(from.0, to.0), high = max(from.1, to.1)
        let forward = to.0 + to.1 >= from.0 + from.1
        typingOverride = nil
        coalescingTyping = false
        anchor = low == high ? nil : forward ? low : high
        cursor = Cursor(path: path, index: forward ? high : low)
        settle()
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

    /// The selection as an equation of its own, for Copy and Cut (nil: no selection). Its slots get the sizes that they
    /// have in the top slot: a fraction out of a superscript is a full-size fraction.
    public var selectedEquation: Equation? {
        guard let r = selection else { return nil }
        var slot = Slot(items: Array(currentSlot.items[r]))
        slot.resize(to: .full)
        var e = Equation(root: slot)
        e.isInline = equation.isInline
        return e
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
        guard let target = verticalTarget(up: up, index: index) else { return false }
        return setCursor(target)
    }

    /// Shift+Up / Shift+Down.
    @discardableResult
    public mutating func selectVertically(up: Bool, index: (SlotPath) -> Int) -> Bool {
        guard let target = verticalTarget(up: up, index: index) else { return false }
        return select(from: selectionStart, to: target)
    }

    private func verticalTarget(up: Bool, index: (SlotPath) -> Int) -> Cursor? {
        var path = cursor.path
        while let p = path.parent {
            if let t = equation.slot(at: p.path)?.items[p.item].template,
               let target = t.kind.verticalNeighbor(of: p.slot, up: up, count: t.slots.count) {
                var dest = p.path.appending(item: p.item, slot: target)
                // Into a slot with lines: the nearest line (#561).
                while let lines = slotPile(at: dest) {
                    dest = dest.appending(item: 0, slot: up ? lines.slots.count - 1 : 0)
                }
                let count = equation.slot(at: dest)?.items.count ?? 0
                return Cursor(path: dest, index: min(max(index(dest), 0), count))
            }
            path = p.path
        }
        return nil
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
        // Typing in a color (Format > Color): the template and what is typed in it take it (#164).
        let color = selection == nil ? typingAttributes.color : pickedColor ?? nil
        t.color = color
        // A new fence gets the Fence Alignment default for its kind (#219).
        if let a = fenceDefaults.alignment(for: kind), a != .axis { t.fenceAlignment = a }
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

    // MARK: Piles

    /// The innermost pile line holding the cursor: the pile's slot path, item and line index.
    private var cursorPileLine: (path: SlotPath, item: Int, line: Int)? {
        guard let p = cursor.path.parent, let t = equation.template(holding: cursor.path),
              t.kind == .pile else { return nil }
        return (p.path, p.item, p.slot)
    }

    private mutating func newLine() -> Bool {
        deleteSelection()
        let i = cursor.index
        let slot = currentSlot
        let before = Array(slot.items[..<i]), after = Array(slot.items[i...])
        if let pl = cursorPileLine {
            equation.modifySlot(at: pl.path) { parent in
                guard case .template(var t) = parent.items[pl.item] else { return }
                t.slots[pl.line].items = before
                t.slots.insert(Slot(items: after, size: slot.size), at: pl.line + 1)
                parent.items[pl.item] = .template(t)
            }
            cursor = Cursor(path: pl.path.appending(item: pl.item, slot: pl.line + 1), index: 0)
            return true
        }
        // The slot becomes a pile of two lines.
        let pile = Template(kind: .pile, slots: [Slot(items: before, size: slot.size), Slot(items: after, size: slot.size)])
        equation.modifySlot(at: cursor.path) { $0.items = [.template(pile)] }
        cursor = Cursor(path: cursor.path.appending(item: 0, slot: 1), index: 0)
        return true
    }

    /// Backspace at the start of a pile line after the first: joins it to the line above.
    /// A pile left with one line goes away; its items go back into the parent slot.
    private mutating func joinPileLine() -> Bool {
        guard let pl = cursorPileLine, pl.line > 0,
              case .template(var t)? = equation.slot(at: pl.path)?.items[pl.item] else { return false }
        let joinAt = t.slots[pl.line - 1].items.count
        t.slots[pl.line - 1].items += t.slots[pl.line].items
        t.slots.remove(at: pl.line)
        if t.slots.count == 1 {
            let items = t.slots[0].items
            equation.modifySlot(at: pl.path) { $0.items.replaceSubrange(pl.item...pl.item, with: items) }
            cursor = Cursor(path: pl.path, index: pl.item + joinAt)
        } else {
            equation.modifySlot(at: pl.path) { $0.items[pl.item] = .template(t) }
            cursor = Cursor(path: pl.path.appending(item: pl.item, slot: pl.line - 1), index: joinAt)
        }
        return true
    }

    // MARK: Embellishments

    /// Changes the marks of the selected characters, else of the character left of the cursor.
    private mutating func embellish(_ change: (inout [Embellishment]) -> Void) -> Bool {
        let range = selection ?? (cursor.index > 0 ? (cursor.index - 1)..<cursor.index : 0..<0)
        let slot = currentSlot
        var changed = false
        var items = slot.items
        for k in range {
            guard case .char(var c) = items[k] else { continue }
            let old = c.embellishments
            change(&c.embellishments)
            if c.embellishments != old { changed = true }
            items[k] = .char(c)
        }
        guard changed else { return false }
        equation.modifySlot(at: cursor.path) { $0.items = items }
        return true
    }

    // MARK: Matrices

    /// Rows and columns of the innermost matrix around the insertion point, or nil.
    public var currentMatrixSize: (rows: Int, columns: Int)? {
        guard let m = cursorMatrixCell, case .matrix(let r, let c) = m.template.kind else { return nil }
        return (r, c)
    }

    /// The innermost pile or matrix around the cursor (Format > Align At Top / Center / Bottom).
    public var currentPileOrMatrix: Template? {
        var path = cursor.path
        while let p = path.parent {
            if let t = equation.slot(at: p.path)?.items[p.item].template {
                switch t.kind {
                case .pile, .matrix: return t
                default: break
                }
            }
            path = p.path
        }
        return nil
    }

    /// The innermost matrix around the cursor: its slot path, item, and the cell holding the cursor.
    private var cursorMatrixCell: (path: SlotPath, item: Int, cell: Int, template: Template)? {
        var path = cursor.path
        while let p = path.parent {
            if let t = equation.slot(at: p.path)?.items[p.item].template, case .matrix = t.kind {
                return (p.path, p.item, p.slot, t)
            }
            path = p.path
        }
        return nil
    }

    private mutating func editMatrix(_ edit: MatrixEdit) -> Bool {
        guard let m = cursorMatrixCell, case .matrix(let rows, let cols) = m.template.kind else { return false }
        var t = m.template
        let row = m.cell / cols, col = m.cell % cols
        let size = t.slots[m.cell].size
        var cells = (0..<rows).map { r in Array(t.slots[(r * cols)..<((r + 1) * cols)]) }
        var aligns = (0..<cols).map { t.alignment(column: $0) }
        var rowAligns = (0..<rows).map { t.rowAlignment($0) }
        // Partition lines: one per boundary; a new row or column brings a boundary with no line.
        var rowLines = (0..<(rows - 1)).map { t.rowLine($0) }
        var colLines = (0..<(cols - 1)).map { t.columnLine($0) }
        var target: (row: Int, col: Int)
        switch edit {
        case .addRowAbove, .addRowBelow:
            let at = edit == .addRowAbove ? row : row + 1
            cells.insert(Array(repeating: Slot(size: size), count: cols), at: at)
            rowAligns.insert(.baseline, at: at)
            rowLines.insert(.none, at: min(at, rowLines.count))
            target = (at, col)
        case .addColumnLeft, .addColumnRight:
            let at = edit == .addColumnLeft ? col : col + 1
            for r in cells.indices { cells[r].insert(Slot(size: size), at: at) }
            aligns.insert(Template.defaultColumnAlignment, at: at)
            colLines.insert(.none, at: min(at, colLines.count))
            target = (row, at)
        case .deleteRow:
            guard rows > 1 else { return false }
            cells.remove(at: row)
            rowAligns.remove(at: row)
            rowLines.remove(at: min(row, rowLines.count - 1))
            target = (min(row, rows - 2), col)
        case .deleteColumn:
            guard cols > 1 else { return false }
            for r in cells.indices { cells[r].remove(at: col) }
            aligns.remove(at: col)
            colLines.remove(at: min(col, colLines.count - 1))
            target = (row, min(col, cols - 2))
        }
        let newCols = cells[0].count
        t.kind = .matrix(rows: cells.count, columns: newCols)
        t.slots = cells.flatMap { $0 }
        t.alignments = aligns.allSatisfy { $0 == Template.defaultColumnAlignment } ? [] : aligns
        t.rowAlignments = rowAligns.allSatisfy { $0 == .baseline } ? [] : rowAligns
        t.rowLines = Template.normalized(rowLines, count: cells.count - 1)
        t.columnLines = Template.normalized(colLines, count: newCols - 1)
        equation.modifySlot(at: m.path) { $0.items[m.item] = .template(t) }
        let cell = target.row * newCols + target.col
        anchor = nil
        cursor = Cursor(path: m.path.appending(item: m.item, slot: cell), index: t.slots[cell].items.count)
        return true
    }

    private mutating func resizeMatrix(rows: Int, columns: Int) -> Bool {
        guard rows >= 1, columns >= 1, let m = cursorMatrixCell,
              case .matrix(let oldRows, let oldCols) = m.template.kind,
              rows != oldRows || columns != oldCols else { return false }
        var t = m.template
        let size = t.slots[0].size
        var slots: [Slot] = []
        for r in 0..<rows {
            for c in 0..<columns {
                slots.append(r < oldRows && c < oldCols ? t.slots[r * oldCols + c] : Slot(size: size))
            }
        }
        t.kind = .matrix(rows: rows, columns: columns)
        t.slots = slots
        if !t.alignments.isEmpty {
            t.alignments = (0..<columns).map { $0 < t.alignments.count ? t.alignments[$0] : Template.defaultColumnAlignment }
        }
        if !t.rowAlignments.isEmpty {
            let r = (0..<rows).map { t.rowAlignment($0) }
            t.rowAlignments = r.allSatisfy { $0 == .baseline } ? [] : r
        }
        t.rowLines = Template.normalized(t.rowLines, count: rows - 1)
        t.columnLines = Template.normalized(t.columnLines, count: columns - 1)
        equation.modifySlot(at: m.path) { $0.items[m.item] = .template(t) }
        let oldRow = m.cell / oldCols, oldCol = m.cell % oldCols
        let cell = min(oldRow, rows - 1) * columns + min(oldCol, columns - 1)
        anchor = nil
        cursor = Cursor(path: m.path.appending(item: m.item, slot: cell), index: t.slots[cell].items.count)
        return true
    }

    /// Sets the alignment of the innermost pile or matrix column around the cursor.
    private mutating func align(_ a: HAlignment) -> Bool {
        var path = cursor.path
        while let p = path.parent {
            if case .template(var t)? = equation.slot(at: p.path)?.items[p.item] {
                switch t.kind {
                case .pile:
                    guard t.alignment() != a else { return false }
                    t.alignments = [a]
                case .matrix(_, let cols):
                    let col = p.slot % cols
                    guard t.alignment(column: col) != a else { return false }
                    var all = (0..<cols).map { t.alignment(column: $0) }
                    all[col] = a
                    t.alignments = all
                default:
                    path = p.path
                    continue
                }
                equation.modifySlot(at: p.path) { $0.items[p.item] = .template(t) }
                return true
            }
            path = p.path
        }
        return false
    }

    /// The fence template that is selected (the selection is exactly one fence), else the
    /// innermost fence around the cursor: its slot path and item.
    private var currentFence: (path: SlotPath, item: Int)? {
        if let r = selection, r.count == 1, let t = currentSlot.items[r.lowerBound].template,
           t.kind.isFence { return (cursor.path, r.lowerBound) }
        var path = cursor.path
        while let p = path.parent {
            if let t = equation.slot(at: p.path)?.items[p.item].template, t.kind.isFence {
                return (p.path, p.item)
            }
            path = p.path
        }
        return nil
    }

    /// Sets the alignment of the current fence (`.axis` is stored as none).
    private mutating func setFenceAlignment(_ change: (FenceAlignment?) -> FenceAlignment) -> Bool {
        guard let f = currentFence, case .template(var t)? = equation.slot(at: f.path)?.items[f.item] else { return false }
        let a = change(t.fenceAlignment)
        let stored: FenceAlignment? = a == .axis ? nil : a
        guard t.fenceAlignment != stored else { return false }
        t.fenceAlignment = stored
        equation.modifySlot(at: f.path) { $0.items[f.item] = .template(t) }
        return true
    }

    /// Sets the vertical alignment of the innermost pile or matrix around the cursor.
    private mutating func verticalAlign(_ v: VAlignment) -> Bool {
        var path = cursor.path
        while let p = path.parent {
            if case .template(var t)? = equation.slot(at: p.path)?.items[p.item] {
                switch t.kind {
                case .pile, .matrix:
                    guard t.verticalAlignment != v else { return false }
                    t.verticalAlignment = v
                    equation.modifySlot(at: p.path) { $0.items[p.item] = .template(t) }
                    return true
                default: break
                }
            }
            path = p.path
        }
        return false
    }

    /// A pile made by Return fills its slot (#424): the slot of a template holds only the
    /// pile. As in MathType 6 the slot *is* the pile, so the caret has no stop beside it:
    /// leaving its first or last line leaves the slot, and arrows go straight into its lines.
    /// The pile that fills the slot at `path`, or nil. The top slot keeps its stops beside the lines.
    private func slotPile(at path: SlotPath) -> Template? {
        guard path.parent != nil, let slot = equation.slot(at: path), slot.items.count == 1,
              case .template(let t) = slot.items[0], t.kind == .pile else { return nil }
        return t
    }

    /// The end of each command and of each other change of the insertion point (#561): beside the lines that fill a
    /// slot, it goes to the start of the first line (index 0) or to the end of the last line. A selection can take
    /// all the lines, so its ends stay beside them.
    private mutating func settle() {
        guard selection == nil else { return }
        while let pile = slotPile(at: cursor.path) {
            let line = cursor.index == 0 ? 0 : pile.slots.count - 1
            cursor = Cursor(path: cursor.path.appending(item: 0, slot: line),
                            index: cursor.index == 0 ? 0 : pile.slots[line].items.count)
            anchor = nil
        }
    }

    /// One step of Left / Right through all insertion points, depth-first, each template's
    /// slots in `TemplateKind.arrowOrder` (left to right on screen).
    private func step(from c: Cursor, forward: Bool) -> Cursor? {
        guard let next = rawStep(from: c, forward: forward) else { return nil }
        // Out of a pile that fills its slot: on out of that slot too (#424).
        if let p = c.path.parent, next.path == p.path, slotPile(at: p.path) != nil {
            return step(from: next, forward: forward)
        }
        return next
    }

    /// One step over an item, a template as a whole; at a slot edge as `step`.
    private func itemStep(forward: Bool) -> Cursor? {
        let i = forward ? cursor.index + 1 : cursor.index - 1
        guard (0...currentSlot.items.count).contains(i) else { return step(from: cursor, forward: forward) }
        return Cursor(path: cursor.path, index: i)
    }

    /// One step over a word (`wordEdge`); at a slot edge as `step`.
    private func wordStep(forward: Bool) -> Cursor? {
        guard let i = wordEdge(forward: forward) else { return step(from: cursor, forward: forward) }
        return Cursor(path: cursor.path, index: i)
    }

    /// The other end of the word next to the insertion point: a run of letters, a number, or one other item. Spaces
    /// before it belong to it. Nil at the slot edge.
    private func wordEdge(forward: Bool) -> Int? {
        enum Kind { case letter, digit, space, other }
        func kind(_ item: Item) -> Kind {
            guard let s = item.char?.scalar else { return .other }
            if MathSpace.isSpace(s) || s.properties.isWhitespace { return .space }
            return s.properties.numericType != nil || s == "." ? .digit : s.properties.isAlphabetic ? .letter : .other
        }
        let items = currentSlot.items, step = forward ? 1 : -1
        var i = cursor.index
        func next() -> Kind? { items.indices.contains(forward ? i : i - 1) ? kind(items[forward ? i : i - 1]) : nil }
        guard next() != nil else { return nil }
        while next() == .space { i += step }
        guard let first = next() else { return i }
        repeat { i += step } while first != .other && next() == first
        return i
    }

    private func rawStep(from c: Cursor, forward: Bool) -> Cursor? {
        guard let slot = equation.slot(at: c.path) else { return nil }
        if forward {
            if c.index < slot.items.count {
                if let t = slot.items[c.index].template {
                    let first = t.kind.arrowOrder(count: t.slots.count)[0]
                    return Cursor(path: c.path.appending(item: c.index, slot: first), index: 0)
                }
                return Cursor(path: c.path, index: c.index + 1)
            }
            guard let p = c.path.parent, let t = equation.template(holding: c.path) else { return nil }
            let order = t.kind.arrowOrder(count: t.slots.count)
            if let k = order.firstIndex(of: p.slot), k + 1 < order.count {
                return Cursor(path: p.path.appending(item: p.item, slot: order[k + 1]), index: 0)
            }
            return Cursor(path: p.path, index: p.item + 1)
        } else {
            if c.index > 0 {
                if let t = slot.items[c.index - 1].template {
                    let last = t.kind.arrowOrder(count: t.slots.count).last!
                    return Cursor(path: c.path.appending(item: c.index - 1, slot: last),
                                  index: t.slots[last].items.count)
                }
                return Cursor(path: c.path, index: c.index - 1)
            }
            guard let p = c.path.parent, let t = equation.template(holding: c.path) else { return nil }
            let order = t.kind.arrowOrder(count: t.slots.count)
            if let k = order.firstIndex(of: p.slot), k > 0 {
                let prev = order[k - 1]
                return Cursor(path: p.path.appending(item: p.item, slot: prev), index: t.slots[prev].items.count)
            }
            return Cursor(path: p.path, index: p.item)
        }
    }

    /// Tab / Shift+Tab (#83), the MathType rule (MathType 5 Mac manual, p.16 and Tutorials 1-3):
    /// Tab goes to the end of the next slot of the template that holds the insertion point;
    /// from its last slot the insertion point leaves the template and lands right after it
    /// in the slot that holds it (the tutorials leave a superscript slot this way). Shift+Tab
    /// mirrors it: the end of the previous slot, or from the first slot, right before the
    /// template. In the top slot there is no template to leave: Tab goes to the end of the
    /// first slot of the next template, and from the last one it goes around through all the
    /// slots (p.16) to the end of the first slot of the equation.
    /// Shift+Tab mirrors it (around to the last slot). With no templates it does nothing.
    private mutating func tab(forward: Bool) -> Bool {
        guard let target = tabTarget(from: cursor, forward: forward) else { return false }
        anchor = nil
        cursor = target
        return true
    }

    private func tabTarget(from cursor: Cursor, forward: Bool) -> Cursor? {
        let target: Cursor
        if let p = cursor.path.parent, let t = equation.template(holding: cursor.path) {
            let k = p.slot + (forward ? 1 : -1)
            if t.slots.indices.contains(k) {
                return Cursor(path: p.path.appending(item: p.item, slot: k), index: t.slots[k].items.count)
            }
            // Out of a pile that fills its slot: the Tab rule again from that slot (#424).
            if slotPile(at: p.path) != nil {
                return tabTarget(from: Cursor(path: p.path, index: forward ? 1 : 0), forward: forward)
            }
            target = Cursor(path: p.path, index: forward ? p.item + 1 : p.item)
        } else {
            // The top slot: the next (previous) template's slot after (before) the insertion
            // point, else around to the first (last) slot. slotPaths[0] is the top slot itself.
            let nested = equation.slotPaths.dropFirst()
            let i = cursor.index
            let ahead = forward ? nested.first { $0.steps[0].item >= i } : nested.last { $0.steps[0].item < i }
            guard let path = ahead ?? (forward ? nested.first : nested.last) else { return nil }
            target = Cursor(path: path, index: equation.slot(at: path)?.items.count ?? 0)
        }
        return target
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
