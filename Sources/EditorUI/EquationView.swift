// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import AppKit
import MathCore
import MathExport
import MathLayout

/// Shows the equation at a zoom, with a blinking insertion point, and takes
/// keyboard input through NSTextInputClient.
///
/// The insertion point is MathType's L shape: a vertical bar as tall as the
/// current slot and a line along the slot's bottom, as wide as the slot.
@MainActor
public final class EquationView: NSView, @preconcurrency NSTextInputClient, NSMenuItemValidation {
    public internal(set) var state = EditorState() {
        didSet {
            if pasteWait == nil, pasteNote != nil, state != oldValue { pasteNote = nil }
            if undoneTeXEntry != nil, state != oldValue { undoneTeXEntry = nil }
            relayout()
        }
    }
    /// 2 = 200%, the MathType default.
    public var zoom: CGFloat = 2 { didSet { fitToContent(); needsDisplay = true } }
    /// Preferences > Workspace Preferences (#222): insertion point and empty slot thickness,
    /// selection, background and empty slot colors.
    public var workspacePreferences = WorkspacePreferences() { didSet { needsDisplay = true } }
    /// Fence Alignment for the fences this view inserts (#219).
    public var fenceDefaults = FenceDefaults()
    /// Called when the Fence Alignment dialog changes the defaults for new fences.
    public var onFenceDefaultsChange: ((FenceDefaults) -> Void)?
    /// Format > Line Spacing…: asks for a spacing in percent of Full, from the current one.
    /// Nil: cancelled. Tests replace it; the default shows `LineSpacingDialog`.
    public var lineSpacingPrompt: (_ percent: Double, _ fullPoints: Double) -> Double? = {
        LineSpacingDialog.run(percent: $0, fullPoints: $1)
    }
    /// Format > Fence Alignment…: asks for the fence's alignment and the new-fence defaults.
    /// Nil: cancelled. Tests replace it; the default shows `FenceAlignmentDialog`.
    public var fenceAlignmentPrompt: (FenceAlignment?, FenceDefaults) -> (FenceAlignment?, FenceDefaults)? = {
        FenceAlignmentDialog.run(current: $0, defaults: $1)
    }
    /// View > Show All: MathType spaces drawn in gray (#220).
    public var showAll = false { didSet { needsDisplay = true } }
    /// View > Show Nesting: gray, recessed slot backgrounds (#220).
    public var showNesting = false { didSet { needsDisplay = true } }
    /// Space from the window edge to the equation, in screen points.
    public var margin = CGPoint(x: 16, y: 16)
    public var layoutEngine = LinearLayout() { didSet { relayout() } }
    /// Called after each edit or caret move.
    public var onChange: ((EquationView) -> Void)?
    /// Called by Edit > Copy and Cut.
    public var onCopy: ((EquationPDF, Equation) -> Void)?
    /// Adds what goes with an exported equation but is not in the editor state: its own style,
    /// size and spacing definitions (#437). The window controller sets it.
    public var withDefinitions: (Equation) -> Equation = { $0 }
    /// The other way: a pasted equation is the whole equation now, with its own definitions (#515). The window
    /// controller sets this and the next two.
    var onPasted: ((Equation) -> Void)?
    /// The look now, and an undo or a redo that brings another one back (#525).
    var look: () -> EquationLook = { EquationLook() }
    var onLook: ((EquationLook) -> Void)?
    /// A shortcut ran, an undo happened (#322: counted, never which keys).
    public var onShortcut: (() -> Void)?
    public var onUndo: (() -> Void)?
    /// Edit > Paste reads here (the editor sets the host's copy pasteboard).
    public var pasteboard: NSPasteboard = UserClipboard.pasteboard
    /// For a paste of a copy from another device (nil: read as any other copy).
    var otherDevice = OtherDevice.live
    /// A paste that waits for the other device.
    var pasteWait: Task<Void, Never>?
    /// Why there is no paste yet: until the next paste or change.
    var pasteNote: PasteNote? { didSet { if pasteNote != oldValue { onChange?(self) } } }

    /// The layout of the whole equation.
    public private(set) var row: RowLayout
    public private(set) var caretVisible = true
    private var blinkTimer: Timer?
    public static let blinkInterval: TimeInterval = 0.53

    public override init(frame: NSRect) {
        row = LinearLayout().layout(Slot())
        super.init(frame: frame)
        // Draw inside the equation area only: since macOS 14 a view does not clip to its
        // bounds by default, so the caret ran over the status bar (#156).
        clipsToBounds = true
        setAccessibilityElement(true)
        setAccessibilityRole(.textArea)
        setAccessibilityLabel("Equation")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public func load(_ equation: Equation) { state = EditorState(equation: equation) }

    // MARK: Geometry

    /// Baseline origin of the equation in view coordinates (y up, top-left anchored). As in the picture for Pages, the
    /// ink at the left of it has its place: the tail of an f, and what the user moved to the left (#572).
    public var baselineOrigin: CGPoint {
        CGPoint(x: margin.x + inkAtTheLeft * zoom, y: bounds.height - margin.y - CGFloat(row.ascent) * zoom)
    }

    /// How far the ink goes to the left of the origin, in layout points.
    private var inkAtTheLeft: CGFloat { max(0, -row.inkBounds.minX) }

    /// The frame of the slot that holds the insertion point.
    public var currentFrame: SlotFrame {
        row.frame(for: state.cursor.path) ?? row.slots[0]
    }

    /// Converts a rect in layout points to view coordinates.
    public func viewRect(_ r: CGRect) -> CGRect {
        let o = baselineOrigin
        return CGRect(x: o.x + r.minX * zoom, y: o.y + r.minY * zoom, width: r.width * zoom, height: r.height * zoom)
    }

    /// The vertical bar of the insertion point in view coordinates: the height of the slot.
    public var caretRect: CGRect {
        let f = currentFrame
        let o = baselineOrigin
        let x = o.x + CGFloat(caretX) * zoom
        return CGRect(x: x.rounded(.down), y: o.y + CGFloat(f.origin.y - f.descent) * zoom,
                      width: workspacePreferences.insertionPoint.points, height: CGFloat(f.ascent + f.descent) * zoom)
    }

    /// Where the next character goes in, in layout points. Next to right-to-left text it depends on the keyboard
    /// layout, as in the text system of macOS (#523).
    private var caretX: Double {
        guard Self.hasRightToLeftText(state.currentSlot) else { return currentFrame.caretX[state.cursor.index] }
        let rightToLeft = KeyLayout.current.typesFromRightToLeft
        if let last = lastCaretX, last.rightToLeft == rightToLeft { return last.x }
        let x = typingX(state)
        lastCaretX = (rightToLeft, x)
        return x
    }
    private var lastCaretX: (rightToLeft: Bool, x: Double)?

    /// Where the next character goes in at the insertion point of `s`, which is this equation: types one and looks
    /// at its place.
    private func typingX(_ s: EditorState) -> Double {
        let gap = s.cursor.index, slot = s.currentSlot
        guard let frame = row.frame(for: s.cursor.path), gap < frame.caretX.count else { return 0 }
        var typed = s
        guard typed.insert(text: KeyLayout.current.typesFromRightToLeft ? "\u{5D0}" : "x"), typed.cursor.index == gap + 1
        else { return frame.caretX[gap] }
        // Only the order counts: any math in place of a template, which can be large.
        let items = typed.currentSlot.items.map { $0.char == nil ? .char(Char("x")) : $0 }
        return frame.x(ofACharacterTypedAt: gap, in: layoutEngine.layout(Slot(items: items, size: slot.size)).slots[0])
    }

    private static func hasRightToLeftText(_ slot: Slot) -> Bool {
        slot.items.contains { $0.char.map { RightToLeft.has($0.scalar) } == true }
    }

    /// The insertion point for a click: the one that shows nearest to `point`. Where two are at the same place, the
    /// one after the letter that was clicked. Sometimes none can show at an end of the text (the right end, with a
    /// Hebrew keyboard). A click there gives the gap next to the math, so the user can go on with the math.
    private func clicked(_ point: CGPoint) -> Cursor {
        let hit = position(at: point)
        guard let frame = row.frame(for: hit.path), let slot = state.equation.slot(at: hit.path), Self.hasRightToLeftText(slot)
        else { return hit }
        let x = Double(layoutPoint(point).x)
        let gaps = RightToLeft.edges(in: slot).union([hit.index - 1, hit.index, hit.index + 1]).filter(frame.caretX.indices.contains).sorted()
        let places = gaps.map { gap in
            var s = state
            s.setCursor(Cursor(path: hit.path, index: gap))
            return typingX(s)
        }
        let nearest = places[RowLayout.nearest(places, x)]
        guard abs(nearest - x) <= abs(frame.caretX[hit.index] - x) + 0.01 else { return hit }
        let there = gaps.indices.filter { abs(places[$0] - nearest) < 0.01 }.map { gaps[$0] }
        return Cursor(path: hit.path, index: (x < nearest ? there.first : there.last) ?? hit.index)
    }

    /// The bottom line of the insertion point: along the bottom of the slot.
    public var caretBaseRect: CGRect {
        let f = viewRect(currentFrame.rect)
        let bar = caretRect
        let left = min(f.minX, bar.minX).rounded(.down)
        return CGRect(x: left, y: bar.minY, width: max(f.maxX, bar.maxX).rounded(.up) - left,
                      height: workspacePreferences.insertionPoint.points)
    }

    /// The box around the highlight of the selected items in view coordinates, or nil.
    public var selectionRect: CGRect? {
        selectionRects.reduce(nil) { $0?.union($1) ?? $1 }
    }

    /// Highlight of the selected items in view coordinates: one piece, or more in right-to-left text (#512).
    public var selectionRects: [CGRect] {
        guard let r = state.selection else { return [] }
        let f = currentFrame
        return f.pieces(of: r).map {
            viewRect(CGRect(x: $0.lowerBound, y: f.origin.y - f.descent, width: $0.upperBound - $0.lowerBound,
                            height: f.ascent + f.descent))
        }
    }

    /// Layout point for a point in view coordinates.
    public func layoutPoint(_ point: CGPoint) -> CGPoint {
        let o = baselineOrigin
        return CGPoint(x: (point.x - o.x) / zoom, y: (point.y - o.y) / zoom)
    }

    /// Gap index in the root slot for a point in view coordinates.
    public func index(at point: CGPoint) -> Int {
        row.hitTest(x: Double((point.x - baselineOrigin.x) / zoom))
    }

    /// Insertion point (slot and gap) for a point in view coordinates.
    public func position(at point: CGPoint) -> Cursor {
        row.hitTest(layoutPoint(point))
    }

    private func relayout() {
        row = timed(.layout) { layoutEngine.layout(state.equation) }
        lastCaretX = nil
        fitToContent()
        restartBlink()
        needsDisplay = true
        onChange?(self)
    }

    // MARK: Scrolling (#155)

    /// The size the equation needs at the zoom, with the margins on each side.
    public var contentSize: CGSize {
        let ink = row.inkBounds
        let width = (inkAtTheLeft + max(CGFloat(row.width), ink.isNull ? 0 : ink.maxX)) * zoom
        let ascent = max(CGFloat(row.ascent), ink.isNull ? 0 : ink.maxY)
        let descent = max(CGFloat(row.descent), ink.isNull ? 0 : -ink.minY)
        return CGSize(width: (width + 2 * margin.x).rounded(.up),
                      height: ((ascent + descent) * zoom + 2 * margin.y).rounded(.up))
    }

    /// In a scroll view: as big as the equation, and at least as big as the visible area, then
    /// scrolls so the insertion point shows. Outside a scroll view the frame is left alone.
    public func fitToContent() {
        guard let clip = superview as? NSClipView else { return }
        let need = contentSize
        let size = NSSize(width: max(need.width, clip.bounds.width), height: max(need.height, clip.bounds.height))
        if frame.size != size {
            // The view is not flipped and the equation hangs from its top: keep the distance
            // from the top of the view to the top of the visible area.
            let fromTop = frame.height - clip.bounds.maxY
            setFrameSize(size)
            let y = size.height - fromTop - clip.bounds.height
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(0, y), size.height - clip.bounds.height)))
            enclosingScrollView?.reflectScrolledClipView(clip)
        }
        scrollCaretToVisible()
    }

    /// The insertion point's vertical bar and some room around it, in view coordinates (the
    /// bottom line runs along the whole slot, which can be wider than the window).
    var caretVisibleRect: CGRect {
        caretRect.insetBy(dx: -margin.x, dy: -margin.y / 2)
    }

    /// Scrolls the enclosing scroll view so the insertion point is in view.
    public func scrollCaretToVisible() {
        guard superview is NSClipView else { return }
        scrollToVisible(caretVisibleRect.intersection(bounds))
    }

    // MARK: Drawing

    public override var isOpaque: Bool { true }

    public override func draw(_ dirtyRect: NSRect) {
        guard waitsForDraw else { return drawEquation(dirtyRect) }
        waitsForDraw = false
        timed(.draw) { drawEquation(dirtyRect) }
    }

    private func drawEquation(_ dirtyRect: NSRect) {
        let w = workspacePreferences
        WorkspacePreferencesDialog.nsColor(w.backgroundColor).setFill()
        dirtyRect.fill()
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        WorkspacePreferencesDialog.nsColor(w.selectionColor).setFill()
        for piece in selectionRects { piece.fill() }
        let o = baselineOrigin
        ctx.saveGState()
        ctx.translateBy(x: o.x, y: o.y)
        ctx.scaleBy(x: zoom, y: zoom)
        Renderer.draw(row, in: ctx, at: .zero, showEmptySlots: true,
                      emptySlotLineWidth: Double(w.emptySlot.points / zoom), emptySlotColor: Renderer.cgColor(w.emptySlotColor),
                      showSpaces: showAll, showNesting: showNesting, spacesColor: Renderer.cgColor(w.spacesColor))
        ctx.restoreGState()
        if caretVisible && isActiveFirstResponder && state.selection == nil {
            NSColor.black.setFill()
            caretRect.fill()
            caretBaseRect.fill()
        }
    }

    /// Light blue (aqua) selection, like MathType.
    public static let selectionColor = NSColor(calibratedRed: 0.70, green: 0.84, blue: 1.0, alpha: 1)

    private var isActiveFirstResponder: Bool {
        window?.firstResponder === self && window?.isKeyWindow == true
    }

    // MARK: Insertion point blink

    private func restartBlink() {
        caretVisible = true
        blinkTimer?.invalidate()
        blinkTimer = nil
        guard window != nil else { return }
        let timer = Timer(timeInterval: Self.blinkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.blink() }
        }
        RunLoop.main.add(timer, forMode: .common)
        blinkTimer = timer
    }

    private func blink() {
        caretVisible.toggle()
        setNeedsDisplay(caretRect.union(caretBaseRect).insetBy(dx: -2, dy: -2))
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { blinkTimer?.invalidate(); blinkTimer = nil } else { restartBlink() }
        // Another keyboard layout: the insertion point can be at the other side of a Hebrew word (#523).
        let changed = NSTextInputContext.keyboardSelectionDidChangeNotification
        NotificationCenter.default.removeObserver(self, name: changed, object: nil)
        if window != nil { NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged), name: changed, object: nil) }
    }

    @objc private func keyboardChanged() {
        guard Self.hasRightToLeftText(state.currentSlot) else { return }
        scrollCaretToVisible()
        restartBlink()
        needsDisplay = true
    }

    // MARK: Responder

    public override var acceptsFirstResponder: Bool { true }

    public override func becomeFirstResponder() -> Bool {
        restartBlink(); needsDisplay = true; return true
    }

    public override func resignFirstResponder() -> Bool {
        needsDisplay = true; return true
    }

    // MARK: Mouse (#500)

    /// Where the selection of a drag starts: nil when the press was not one that a drag extends.
    private var dragStart: Cursor?
    /// `dragStart` is a gap that the user sees or selected, and not the place of a press.
    private var startIsSelected = false
    /// The insertion point of the press.
    private var pressed: Cursor?
    /// The last press put a TeX entry in, and the letters moved under the mouse: where it was in the window, and the place
    /// that the user clicked (#556). For the second click of a double-click, and for a hand that is not still.
    private var pressOnMovedText: (location: CGPoint, place: Cursor)?
    /// How far the mouse goes, in points, before that press is a drag.
    private static let dragDistance: CGFloat = 4

    /// Selects from `dragStart` to `end`, a place on the screen.
    private func select(in s: inout EditorState, to end: Cursor) {
        guard var start = dragStart else { return }
        var end = end
        // In right-to-left text the ends change places (#512).
        if start.path == end.path, let f = row.frame(for: start.path) {
            (start.index, end.index) = f.dragEnds(from: start.index, to: end.index, startIsSelected: startIsSelected)
        }
        // Nothing to select yet: a click, also when the hand is not still.
        if start == end, !startIsSelected, let pressed { s.setCursor(pressed) } else { s.select(from: start, to: end) }
    }

    /// A click puts the insertion point there, with Shift it extends the selection to there. A double-click selects
    /// the slot (M5 "Selecting Entire Slots"). An open TeX entry goes in first; if it cannot, the click does nothing (#556).
    public override func mouseDown(with event: NSEvent) {
        onPointer?(event.timestamp)
        window?.makeFirstResponder(self)
        endOpenShortcut()
        let point = convert(event.locationInWindow, from: nil)
        // In the equation as the user sees it: before the TeX goes in.
        var position = position(at: point), caret = clicked(point)
        dragStart = nil
        if texEntry != nil {
            let seen = state
            guard completeTeXEntry() else { return }
            position = place(of: position, in: seen)
            caret = place(of: caret, in: seen)
            pressOnMovedText = (event.locationInWindow, position)
        } else if event.clickCount > 1, let first = pressOnMovedText {
            position = first.place
        } else {
            pressOnMovedText = nil
        }
        var s = state
        if event.clickCount > 1 {
            s.setCursor(position)
            s.apply(.selectSlot) // false: an empty slot
        } else {
            let extends = event.modifierFlags.contains(.shift)
            dragStart = extends ? state.selectionStart : position
            startIsSelected = extends && (state.selection != nil || caretX != currentFrame.caretX[state.cursor.index])
            pressed = extends ? nil : caret
            select(in: &s, to: position)
        }
        state = s
    }

    /// Where `c`, a place in `old`, is now that TeX went in at the insertion point of `old` or over its selection. The
    /// place of the insertion point itself is after the TeX.
    private func place(of c: Cursor, in old: EditorState) -> Cursor {
        let path = old.cursor.path, depth = path.steps.count
        guard state.equation != old.equation, c.path.hasPrefix(path),
              let count = state.equation.slot(at: path)?.items.count else { return c }
        let taken = old.selection ?? old.cursor.index..<old.cursor.index
        let growth = count - old.currentSlot.items.count
        var c = c
        if c.path == path {
            if c.index >= taken.upperBound { c.index += growth } else if c.index > taken.lowerBound { c.index = taken.upperBound + growth }
        } else if c.path.steps[depth].item >= taken.upperBound {
            c.path.steps[depth].item += growth
        } else if c.path.steps[depth].item >= taken.lowerBound {
            c = Cursor(path: path, index: taken.upperBound + growth) // in a template that the TeX replaced
        }
        return c
    }

    public override func mouseDragged(with event: NSEvent) {
        // TeX that began with the button down keeps its place.
        guard let dragStart, texEntry == nil else { return }
        onPointer?(event.timestamp)
        if let press = pressOnMovedText {
            let p = event.locationInWindow
            guard hypot(p.x - press.location.x, p.y - press.location.y) >= Self.dragDistance else { return }
            pressOnMovedText = nil
        }
        var s = state
        select(in: &s, to: dragPosition(convert(event.locationInWindow, from: nil), from: dragStart))
        if s.cursor != state.cursor || s.anchor != state.anchor { state = s }
    }

    public override func mouseUp(with event: NSEvent) { dragStart = nil }

    /// A drag along a small slot is not exact: above or below it, but not past its ends and not in another slot, it
    /// stays in the slot where it began. Else a drag in a superscript selects the superscript itself.
    private func dragPosition(_ point: CGPoint, from start: Cursor) -> Cursor {
        let hit = position(at: point), x = Double(layoutPoint(point).x)
        guard start.path != hit.path, start.path.hasPrefix(hit.path), let f = row.frame(for: start.path),
              (Double(f.rect.minX)...Double(f.rect.maxX)).contains(x) else { return hit }
        return Cursor(path: start.path, index: RowLayout.nearest(f.caretX, x))
    }

    /// MathType shortcuts and key sequences (Cmd+T…, Cmd+G…).
    public let keys = EditorKeyHandler()

    /// A key event that this view is about to handle, by its time only (`EditorSpeed`).
    var onKey: ((TimeInterval) -> Void)?
    /// The same for a click or a step of a drag.
    var onPointer: ((TimeInterval) -> Void)?
    /// The time of the layout and of the drawing of a change.
    var onWork: ((EditorStage, Double) -> Void)?

    /// A change is not drawn yet. `needsDisplay` cannot say it: for a view with a layer it reads false
    /// directly after it was set. The blink of the insertion point does not count.
    private(set) var waitsForDraw = false
    public override var needsDisplay: Bool {
        get { super.needsDisplay }
        set { super.needsDisplay = newValue; if newValue { waitsForDraw = true } }
    }

    private func timed<T>(_ stage: EditorStage, _ work: () -> T) -> T {
        let start = ContinuousClock.now
        defer { onWork?(stage, (ContinuousClock.now - start) / .milliseconds(1)) }
        return work()
    }

    /// Runs the toolbar keys (Cmd+F5..F10, #354); the window controller sets it. False: not done.
    public var onToolbarCommand: ((EditorCommand) -> Bool)?

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // TeX entry: the keys are text (Cmd keys still reach the menus).
        if texEntry != nil { return super.performKeyEquivalent(with: event) }
        return handleKey(event) || super.performKeyEquivalent(with: event)
    }

    public override func keyDown(with event: NSEvent) {
        if texEntry != nil { onKey?(event.timestamp); interpretKeyEvents([event]); return }
        if !handleKey(event) { interpretKeyEvents([event]) } // NSTextInputClient path
    }

    // MARK: TeX entry (#249)

    /// The TeX being typed (Workspace Preferences > Allow TeX language entry from the keyboard):
    /// a backslash starts it, Return reads it into the equation, Escape drops it, Delete takes
    /// back a character. Nil: not in TeX entry. The status bar shows it.
    public internal(set) var texEntry: String? { didSet { texNote = nil; undoneTeXEntry = nil; onChange?(self) } }

    /// The TeX entry for the status bar, which has one line: ↵ for each new line of a paste (#545).
    var texEntryInOneLine: String? { texEntry.map { String($0.map { $0.isNewline ? "\u{21B5}" : $0 }) } }

    /// The TeX entry that Undo took away: Redo brings it back, until the next change (#499).
    private var undoneTeXEntry: String?

    /// Why the open TeX entry did not go into the equation, for the status bar: until the entry changes (#499).
    private(set) var texNote: String? { didSet { if texNote != oldValue { onChange?(self) } } }

    /// There is something for the document, also when it is only a TeX entry.
    public var hasContent: Bool { !state.equation.root.items.isEmpty || texEntry != nil }

    /// A click and a pick from the toolbar or a menu end an open first key of a two-key shortcut: the next key is a
    /// letter (#575, #588). A command from the keys has ended it before.
    func endOpenShortcut() {
        guard keys.pendingPrefixDescription != nil else { return }
        keys.reset()
        onChange?(self)
    }

    /// Before a command that reads or changes the equation (a close, an Update, a copy, a pick from the toolbar or a menu,
    /// #547): puts an open TeX entry in, as Return does and as an undo step of its own. False: that would not give all
    /// that was typed. The entry stays as it is, the command must not go on, and `texNote` says why (#499).
    public func completeTeXEntry() -> Bool {
        endOpenShortcut()
        guard let tex = texEntry else { return true }
        switch TeXReader.problem(in: tex) {
        case .notComplete?: texNote = "The TeX is not complete. Correct it, or press Esc to drop it."
        case .unknownCommand(let c)?: texNote = "\(c) is not known. Press Return to keep it as text, or Esc to drop it."
        case .unknownColor(let c)?: texNote = Self.message(unknownColor: c)
        case nil: return finishTeXEntry()
        }
        AlertSound.play()
        return false
    }

    private static func message(unknownColor name: String) -> String {
        "The color \(name) is not known. Press Return to go on without it, or Esc to drop the TeX."
    }

    /// Return: puts the entry in as it can be read. A color that would be lost needs a second Return (#540).
    private func endTeXEntry() {
        if let tex = texEntry, case .unknownColor(let c)? = TeXReader.problem(in: tex), texNote != Self.message(unknownColor: c) {
            texNote = Self.message(unknownColor: c)
            AlertSound.play()
        } else {
            finishTeXEntry()
        }
    }

    /// False: the equation has no room for it (#73). The entry stays.
    @discardableResult
    private func finishTeXEntry() -> Bool {
        guard let tex = texEntry else { return true }
        let items = TeXReader.items(tex).map { Slot(items: $0).withMarksOnLetters().items }
        var s = state
        // Nil: too deep for the reader (#510).
        guard let items, items.isEmpty || s.insert(items: items, inTypingColor: true) else {
            texNote = "The equation has no room for this TeX: it takes \(EquationCodec.Limits.maxDepth) templates inside each other. "
                + "Press Esc to drop it."
            AlertSound.play()
            return false
        }
        state = s
        texEntry = nil
        // TeX that ends with a sum, integral or product: the insertion point goes to the end of
        // its operand, as when the template is inserted, so a superscript typed next belongs to
        // the operand (#305; best guess for the 6.x flow).
        if case .template(let t)? = items.last, case .bigOperator = t.kind, state.cursor.index > 0 {
            var s = state
            let path = s.cursor.path.appending(item: s.cursor.index - 1, slot: 0)
            if s.setCursor(Cursor(path: path, index: t.slots[0].items.count)) { state = s }
        }
        return true
    }

    /// Handles a text-input command during TeX entry. False: not in TeX entry.
    private func texEntryCommand(_ selector: Selector) -> Bool {
        guard let tex = texEntry else { return false }
        switch selector {
        case #selector(insertNewline(_:)), #selector(insertLineBreak(_:)), #selector(insertTab(_:)):
            endTeXEntry()
        case #selector(cancelOperation(_:)):
            texEntry = nil
        case #selector(deleteBackward(_:)):
            let rest = String(tex.dropLast())
            texEntry = rest.isEmpty ? nil : rest
        default:
            AlertSound.play()
        }
        return true
    }

    /// Shortcut path. Returns true if the event was consumed.
    private func handleKey(_ event: NSEvent) -> Bool {
        // performKeyEquivalent reaches every view in the window; only the focused one handles keys.
        guard window?.firstResponder === self else { return false }
        onKey?(event.timestamp)
        let result = keys.handle(event)
        onChange?(self) // shows or clears the pending prefix
        switch result {
        case .command(let c):
            onShortcut?()
            // A toolbar part that does not show takes no keyboard (#354).
            if !perform(c), case .focusToolbar = c { AlertSound.play() }
            return true
        case .prefixPending: return true
        case .cancelled: AlertSound.play(); return true
        case .passThrough: return false
        }
    }

    /// A key that the toolbar does not use while it has the keyboard (#354). Cmd+F5..F10 run
    /// here and leave the keyboard in the toolbar; another shortcut, or typing, brings the
    /// keyboard back to the equation first. `keyEquivalent`: a key with Cmd or Control, which
    /// the menus get when no shortcut takes it. Returns true when the key was used.
    public func handleKeyFromToolbar(_ event: NSEvent, keyEquivalent: Bool) -> Bool {
        onKey?(event.timestamp)
        let result = keys.handle(event)
        onChange?(self)
        switch result {
        case .command(let c):
            switch c {
            case .focusToolbar, .bringTabToFront:
                if !perform(c) { AlertSound.play() }
            default:
                window?.makeFirstResponder(self)
                perform(c)
            }
            return true
        case .prefixPending: return true
        case .cancelled: AlertSound.play(); return true
        case .passThrough:
            if keyEquivalent { return false }
            window?.makeFirstResponder(self)
            interpretKeyEvents([event])
            return true
        }
    }

    /// The template each M2 shortcut inserts.
    static let templates: [EditorCommand: TemplateKind] = [
        .fraction: .fraction, .reducedFraction: .reducedFraction,
        .diagonalFraction: .diagonalFraction, .slashFraction: .slashFraction,
        .squareRoot: .squareRoot, .nthRoot: .nthRoot,
        .superscript: .superscript, .subscript: .subscript, .subSuperscript: .subSuperscript,
        .parentheses: .parentheses, .brackets: .brackets, .braces: .braces, .absoluteValue: .absoluteValue,
    ]

    /// Asks for a matrix size and column alignment (Control+M, N and Change Matrix…), starting
    /// from the given values. Nil: cancelled. Tests replace it; the default shows `MatrixDialog`.
    public var matrixPrompt: (MatrixSpec) -> MatrixSpec? = { MatrixDialog.run($0) }

    /// Asks for a color (Format > Color > Other…), starting from the given one (nil: black).
    /// Nil: cancelled. Tests replace it; the default shows `ColorMenu.run`.
    public var colorPrompt: (EquationColor?) -> EquationColor? = { ColorMenu.run($0) }

    /// Asks for the length of a variable-size row or column (true: row), starting from `length`.
    /// Nil: cancelled. Tests replace it; the default shows `MatrixDialog.runVector`.
    public var vectorLengthPrompt: (_ row: Bool, _ length: Int) -> Int? = {
        MatrixDialog.runVector(row: $0, length: $1)
    }

    /// The template a command inserts, if any.
    public static func templateKind(for command: EditorCommand) -> TemplateKind? {
        if let kind = templates[command] { return kind }
        switch command {
        case .sumWithLimits: return .bigOperator(.sum, .underOver)
        case .integralWithLimits: return .bigOperator(.integral, .subSup)
        case .matrix(let r, let c): return .matrix(rows: r, columns: c)
        case .template(let k): return k
        default: return nil
        }
    }

    /// Runs a shortcut, palette or menu command: templates, Greek characters,
    /// Tab / Shift+Tab, styles, sizes, spaces, embellishments and matrix edits.
    /// Nudge (Cmd+arrows) moves the selection one screen pixel: 1 pt at 100%, 1/8 pt at 800% (#219).
    @discardableResult
    public func perform(_ command: EditorCommand) -> Bool {
        switch command {
        case .focusToolbar, .bringTabToFront: break // nothing for the equation
        default: guard completeTeXEntry() else { return false }
        }
        if let kind = Self.templateKind(for: command) { return perform(.insertTemplate(kind)) }
        switch command {
        case .greekCharacter(let c):
            // One Greek character in Greek style (L.C. or U.C. Greek); the typing style stays.
            guard let scalar = c.unicodeScalars.first else { return false }
            return perform(.insertChar(Char(scalar, style: GreekLetters.style(for: scalar))))
        case .symbol(let s, let style): return perform(.insertChar(Char(s, style: style)))
        case .styledCharacter(let c, let style):
            // One character in the one-shot style, then typing goes on in the style it had:
            // Vector-Matrix and User styles carry on from the character on the left (#117).
            var s = state
            let before = s.typingAttributes
            var changed = false
            for scalar in c.unicodeScalars where s.apply(.insertChar(Char(scalar, style: style))) { changed = true }
            guard changed else { return false }
            s.applyStyle(before.style)
            state = s
            return true
        case .style(let name): return applyStyle(StyleSizeMenus.choice(for: name))
        case .smaller: return stepSize(by: -1)
        case .larger: return stepSize(by: 1)
        case .thinSpace: return perform(.insertChar(Char(MathSpace.thin, style: .text)))
        case .thickSpace: return perform(.insertChar(Char(MathSpace.thick, style: .text)))
        case .zeroSpace: return perform(.insertChar(Char(MathSpace.zero, style: .text)))
        case .onePointSpace: return perform(.insertChar(Char(MathSpace.onePoint, style: .text)))
        case .emSpace: return perform(.insertChar(Char(MathSpace.em, style: .text)))
        case .nextSlot: return perform(EditCommand.nextSlot)
        case .previousSlot: return perform(EditCommand.previousSlot)
        case .selectSlot: return perform(EditCommand.selectSlot)
        case .skipLeft: return perform(EditCommand.skipLeft)
        case .skipRight: return perform(EditCommand.skipRight)
        case .embellish(let e): return perform(EditCommand.embellish(e))
        case .removeEmbellishments: return perform(EditCommand.removeEmbellishments)
        case .matrixEdit(let e): return perform(EditCommand.matrix(e))
        case .align(let a): return perform(EditCommand.align(a))
        case .verticalAlign(let v): return perform(EditCommand.verticalAlign(v))
        case .rotateFenceAlignment: return perform(EditCommand.rotateFenceAlignment)
        case .focusToolbar, .bringTabToFront: return onToolbarCommand?(command) ?? false
        case .nudge(let d):
            // One pixel at the current zoom (M5 p.104), y up.
            let step = Double(1 / zoom)
            switch d {
            case .left: return perform(EditCommand.nudge(dx: -step, dy: 0))
            case .right: return perform(EditCommand.nudge(dx: step, dy: 0))
            case .up: return perform(EditCommand.nudge(dx: 0, dy: step))
            case .down: return perform(EditCommand.nudge(dx: 0, dy: -step))
            }
        case .matrixDialog:
            guard let spec = matrixPrompt(MatrixSpec(rows: 2, columns: 2)) else { return false }
            return performAsOneStep { s in
                guard s.apply(.insertTemplate(.matrix(rows: spec.rows, columns: spec.columns))) else { return false }
                Self.setMatrixFormat(spec, in: &s)
                return true
            }
        case .vectorDialog(let row):
            guard let n = vectorLengthPrompt(row, 3) else { return false }
            return perform(.insertTemplate(row ? .matrix(rows: 1, columns: n) : .matrix(rows: n, columns: 1)))
        case .changeMatrix:
            guard let current = state.currentMatrixSize else { AlertSound.play(); return false }
            guard let t = currentMatrix, let spec = matrixPrompt(MatrixSpec(t)) else { return false }
            guard spec != MatrixSpec(t) else { return false } // OK with no change
            return performAsOneStep { s in
                if (spec.rows, spec.columns) != (current.rows, current.columns),
                   !s.apply(.resizeMatrix(rows: spec.rows, columns: spec.columns)) { return false }
                Self.setMatrixFormat(spec, in: &s)
                return true
            }
        default:
            return false
        }
    }

    private func performAsOneStep(_ body: (inout EditorState) -> Bool) -> Bool {
        var s = state
        guard s.asOneStep(body) else { AlertSound.play(); return false }
        state = s
        return true
    }

    /// The innermost matrix around the insertion point and where it is.
    private static func matrixLocation(in eq: Equation, cursor: Cursor) -> (path: SlotPath, item: Int, template: Template)? {
        var path = cursor.path
        while let p = path.parent {
            if let t = eq.slot(at: p.path)?.items[p.item].template, case .matrix = t.kind { return (p.path, p.item, t) }
            path = p.path
        }
        return nil
    }

    /// The innermost matrix around the insertion point.
    var currentMatrix: Template? { Self.matrixLocation(in: state.equation, cursor: state.cursor)?.template }

    /// Sets the innermost matrix from the Matrix dialog: every column to the column alignment, every row to the row
    /// alignment (if they are not mixed), equal widths / heights, partition lines.
    private static func setMatrixFormat(_ spec: MatrixSpec, in s: inout EditorState) {
        s.edit { eq, cursor, _ in
            guard let m = matrixLocation(in: eq, cursor: cursor),
                  case .matrix(let rows, let cols) = m.template.kind else { return false }
            var t = m.template
            if let a = spec.columnAlignment {
                t.alignments = a == Template.defaultColumnAlignment ? [] : Array(repeating: a, count: cols)
            }
            if let r = spec.rowAlignment { t.rowAlignments = r == .baseline ? [] : Array(repeating: r, count: rows) }
            t.equalColumnWidths = spec.equalColumnWidths
            t.equalRowHeights = spec.equalRowHeights
            t.columnLines = Template.normalized(spec.columnLines, count: cols - 1)
            t.rowLines = Template.normalized(spec.rowLines, count: rows - 1)
            return eq.modifySlot(at: m.path) { $0.items[m.item] = .template(t) }
        }
    }

    // MARK: Format menu

    @objc public func alignLeft(_ sender: Any?) { perform(EditorCommand.align(.left)) }
    @objc public func alignCenter(_ sender: Any?) { perform(EditorCommand.align(.center)) }
    @objc public func alignRight(_ sender: Any?) { perform(EditorCommand.align(.right)) }
    @objc public func alignAtEquals(_ sender: Any?) { perform(EditorCommand.align(.equals)) }
    @objc public func alignAtDecimal(_ sender: Any?) { perform(EditorCommand.align(.decimal)) }
    @objc public func alignAtTop(_ sender: Any?) { perform(EditorCommand.verticalAlign(.top)) }
    @objc public func alignAtCenter(_ sender: Any?) { perform(EditorCommand.verticalAlign(.center)) }
    @objc public func alignAtBottom(_ sender: Any?) { perform(EditorCommand.verticalAlign(.bottom)) }
    @objc public func addRowAbove(_ sender: Any?) { perform(EditorCommand.matrixEdit(.addRowAbove)) }
    @objc public func addRowBelow(_ sender: Any?) { perform(EditorCommand.matrixEdit(.addRowBelow)) }
    @objc public func addColumnLeft(_ sender: Any?) { perform(EditorCommand.matrixEdit(.addColumnLeft)) }
    @objc public func addColumnRight(_ sender: Any?) { perform(EditorCommand.matrixEdit(.addColumnRight)) }
    @objc public func deleteRow(_ sender: Any?) { perform(EditorCommand.matrixEdit(.deleteRow)) }
    @objc public func deleteColumn(_ sender: Any?) { perform(EditorCommand.matrixEdit(.deleteColumn)) }
    @objc public func changeMatrix(_ sender: Any?) { perform(EditorCommand.changeMatrix) }

    /// Applies one edit command (also the entry point for tests).
    @discardableResult
    public func perform(_ command: EditCommand) -> Bool {
        guard completeTeXEntry() else { return false }
        var s = state
        s.fenceDefaults = fenceDefaults
        let ok: Bool
        switch command {
        case .moveUp, .moveDown, .selectUp, .selectDown:
            // Keep the caret x: the nearest gap in the target slot.
            let x = currentFrame.caretX[state.cursor.index]
            let row = self.row
            let index = { (path: SlotPath) in row.frame(for: path).map { RowLayout.nearest($0.caretX, x) } ?? 0 }
            ok = command == .moveUp || command == .moveDown ? s.moveVertically(up: command == .moveUp, index: index)
                : s.selectVertically(up: command == .selectUp, index: index)
        default:
            ok = s.apply(command)
        }
        guard ok else { AlertSound.play(); return false }
        state = s
        return true
    }

    // MARK: Undo

    /// An open TeX entry is what the user typed last: Undo takes that away, not a part of the equation.
    @objc public func undo(_ sender: Any?) {
        endOpenShortcut()
        if let tex = texEntry {
            texEntry = nil
            undoneTeXEntry = tex
            onUndo?()
            return
        }
        guard step({ $0.undo(look: &$1) }) else { AlertSound.play(); return }
        onUndo?()
    }

    @objc public func redo(_ sender: Any?) {
        endOpenShortcut()
        if let tex = undoneTeXEntry { texEntry = tex; return }
        guard texEntry == nil, step({ $0.redo(look: &$1) }) else { AlertSound.play(); return }
    }

    /// A step for Undo that changed the look and not the equation (#637).
    func lookChanged(from old: EquationLook, to new: EquationLook, in dialog: Int?) {
        var s = state
        s.lookChanged(from: old, to: new, in: dialog)
        state = s
    }

    /// An undo or a redo, with the look if the step changed it.
    private func step(_ body: (inout EditorState, inout EquationLook) -> Bool) -> Bool {
        let before = look()
        var s = state, look = before
        guard body(&s, &look) else { return false }
        if look != before { onLook?(look) }
        state = s
        return true
    }

    // MARK: Edit menu

    /// The selection, else the whole equation (#500).
    @objc public func copy(_ sender: Any?) {
        guard completeTeXEntry() else { return }
        let equation = withDefinitions(state.selectedEquation ?? state.equation)
        guard !equation.root.items.isEmpty,
              let pdf = try? PDFWriter.make(equation, layout: layoutEngine) else {
            AlertSound.play()
            return
        }
        onCopy?(pdf, equation)
        FeatureUse.exportCopied(.picture)
    }

    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if let ok = validateStyleSize(item) { return ok }
        if let ok = validateColor(item) { return ok }
        if let ok = validateFormatItems(item) { return ok }
        if item.action == #selector(copy(_:)) { return hasContent }
        if let ok = validateEditMenu(item) { return ok }
        if item.action == #selector(undo(_:)) { return state.canUndo || texEntry != nil }
        if item.action == #selector(redo(_:)) { return state.canRedo && texEntry == nil || undoneTeXEntry != nil }
        // Align At Top / Center / Bottom: a mark on the current one (Center when outside a pile
        // or matrix: the default, the diamond in the 6.x menu).
        let vertical: [Selector: VAlignment] = [#selector(alignAtTop(_:)): .top, #selector(alignAtCenter(_:)): .center,
                                                #selector(alignAtBottom(_:)): .bottom]
        if let action = item.action, let v = vertical[action] {
            item.state = (state.currentPileOrMatrix?.verticalAlignment ?? .center) == v ? .on : .off
            return true
        }
        let matrixActions: [Selector] = [#selector(addRowAbove(_:)), #selector(addRowBelow(_:)),
                                         #selector(addColumnLeft(_:)), #selector(addColumnRight(_:)),
                                         #selector(deleteRow(_:)), #selector(deleteColumn(_:)), #selector(changeMatrix(_:))]
        if let action = item.action, matrixActions.contains(action) {
            guard let size = state.currentMatrixSize else { return false }
            if action == #selector(deleteRow(_:)) { return size.rows > 1 }
            if action == #selector(deleteColumn(_:)) { return size.columns > 1 }
        }
        return true
    }

    // MARK: NSTextInputClient

    /// The range that an input method said it replaces, and the state at that time.
    private var composition: (range: NSRange, state: EditorState, texEntry: String?)?
    private var rangeOfComposition: NSRange? {
        composition.flatMap { $0.state == state && $0.texEntry == texEntry ? $0.range : nil }
    }

    public func insertText(_ string: Any, replacementRange: NSRange) {
        let text = ((string as? NSAttributedString)?.string ?? (string as? String) ?? "").withComposedAccents
        let range = replacementRange.location == NSNotFound ? rangeOfComposition : replacementRange
        composition = nil
        if let tex = texEntry {
            let inTeX = range.flatMap { $0.length <= tex.utf16.count ? Range($0, in: tex) : nil }
            texEntry = inTeX.map { tex.replacingCharacters(in: $0, with: text) } ?? tex + text
            return
        }
        if workspacePreferences.allowTeXEntry, text.hasPrefix("\\") {
            texEntry = text
            return
        }
        var s = state
        if let range, range != selectedRange(), let gaps = gaps(in: range) {
            // The accent popup replaces the letter that the user holds (#569).
            let path = s.cursor.path
            s.select(from: Cursor(path: path, index: gaps.lowerBound), to: Cursor(path: path, index: gaps.upperBound))
            if text.isEmpty, !gaps.isEmpty, s.apply(.deleteBackward) { state = s }
        }
        if Self.insert(text, in: &s) { state = s }
    }

    /// Text as typed. A mark that follows its letter, as in x̄, goes on the letter, in one undo step (#585).
    private static func insert(_ text: String, in s: inout EditorState) -> Bool {
        let chars = Slot(text: text).withMarksOnLetters().items.compactMap(\.char)
        guard chars.contains(where: { !$0.embellishments.isEmpty }) else { return s.insert(text: text) }
        return s.asOneStep { s in
            var changed = false
            for c in chars where s.apply(.insert(c.scalar)) {
                changed = true
                for mark in c.embellishments { s.apply(.embellish(mark)) }
            }
            return changed
        }
    }

    public override func doCommand(by selector: Selector) {
        let map: [Selector: EditCommand] = [
            #selector(deleteBackward(_:)): .deleteBackward,
            #selector(deleteForward(_:)): .deleteForward,
            #selector(moveLeft(_:)): .moveLeft,
            #selector(moveRight(_:)): .moveRight,
            #selector(moveUp(_:)): .moveUp,
            #selector(moveDown(_:)): .moveDown,
            #selector(moveLeftAndModifySelection(_:)): .selectLeft,
            #selector(moveRightAndModifySelection(_:)): .selectRight,
            #selector(moveUpAndModifySelection(_:)): .selectUp,
            #selector(moveDownAndModifySelection(_:)): .selectDown,
            #selector(moveWordLeft(_:)): .moveWordLeft,
            #selector(moveWordRight(_:)): .moveWordRight,
            #selector(moveWordLeftAndModifySelection(_:)): .selectWordLeft,
            #selector(moveWordRightAndModifySelection(_:)): .selectWordRight,
            #selector(moveToBeginningOfLineAndModifySelection(_:)): .selectHome,
            #selector(moveToLeftEndOfLineAndModifySelection(_:)): .selectHome,
            #selector(moveToBeginningOfDocumentAndModifySelection(_:)): .selectHome, // Shift+Home
            #selector(moveToEndOfLineAndModifySelection(_:)): .selectEnd,
            #selector(moveToRightEndOfLineAndModifySelection(_:)): .selectEnd,
            #selector(moveToEndOfDocumentAndModifySelection(_:)): .selectEnd, // Shift+End
            #selector(deleteWordBackward(_:)): .deleteWordBackward,
            #selector(deleteWordForward(_:)): .deleteWordForward,
            #selector(deleteToBeginningOfLine(_:)): .deleteToSlotStart,
            #selector(insertTab(_:)): .nextSlot,
            #selector(insertBacktab(_:)): .previousSlot,
            #selector(insertNewline(_:)): .newLine,
            #selector(moveToBeginningOfLine(_:)): .moveHome,
            #selector(moveToLeftEndOfLine(_:)): .moveHome,
            #selector(scrollToBeginningOfDocument(_:)): .moveHome, // Home key
            #selector(moveToEndOfLine(_:)): .moveEnd,
            #selector(moveToRightEndOfLine(_:)): .moveEnd,
            #selector(scrollToEndOfDocument(_:)): .moveEnd, // End key
        ]
        if texEntryCommand(selector) { return }
        if let command = map[selector] { perform(command) } else { super.doCommand(by: selector) }
    }

    /// The view does not show the text of an input method before it is complete. But it can come with a range that it
    /// replaces, and then `insertText` comes with none: the accent popup with the arrow keys (#569).
    public func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let length = (string as? NSAttributedString)?.length ?? (string as? NSString)?.length ?? 0
        if length == 0 { composition = nil } else if replacementRange.location != NSNotFound { composition = (replacementRange, state, texEntry) }
    }
    public func unmarkText() { composition = nil }
    public func selectedRange() -> NSRange {
        if let texEntry { return NSRange(location: texEntry.utf16.count, length: 0) }
        let gaps = state.selection ?? state.cursor.index..<state.cursor.index, offsets = inputOffsets
        return NSRange(location: offsets[gaps.lowerBound], length: offsets[gaps.upperBound] - offsets[gaps.lowerBound])
    }
    public func markedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
    public func hasMarkedText() -> Bool { false }
    public func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        let text = inputText as NSString
        guard range.location != NSNotFound, range.location < text.length || range.length == 0 && range.location == text.length else { return nil }
        let there = NSRange(location: range.location, length: min(range.length, text.length - range.location))
        actualRange?.pointee = there
        return NSAttributedString(string: text.substring(with: there))
    }
    public func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    public func characterIndex(for point: NSPoint) -> Int {
        guard let window else { return NSNotFound }
        let hit = position(at: convert(window.convertPoint(fromScreen: point), from: nil))
        return texEntry == nil && hit.path == state.cursor.path ? inputOffsets[hit.index] : NSNotFound
    }
    public func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        window?.convertToScreen(convert(caretRect, to: nil)) ?? .zero
    }

    // MARK: Accessibility (#570)

    /// The equation as words, made again when it changed.
    private var spoken: SpokenEquation {
        let functions = layoutEngine.functionNames
        if let last = lastSpoken, last.equation == state.equation, last.functions == functions { return last.words }
        let words = SpokenEquation(state.equation, functions: functions)
        lastSpoken = (state.equation, functions, words)
        return words
    }
    private var lastSpoken: (equation: Equation, functions: [String], words: SpokenEquation)?

    /// The words, such as "x to the power of 2".
    public override func accessibilityValue() -> Any? { spoken.text }
    public override func accessibilityNumberOfCharacters() -> Int { spoken.length }
    public override func accessibilityVisibleCharacterRange() -> NSRange { NSRange(location: 0, length: spoken.length) }

    /// The selection, or the insertion point with the length 0.
    public override func accessibilitySelectedTextRange() -> NSRange {
        if let items = state.selection { return spoken.range(of: items, in: state.cursor.path) }
        return NSRange(location: spoken.offset(of: state.cursor), length: 0)
    }
    public override func accessibilitySelectedTextRanges() -> [NSValue]? { [NSValue(range: accessibilitySelectedTextRange())] }
    public override func accessibilitySelectedText() -> String? { accessibilityString(for: accessibilitySelectedTextRange()) }

    /// VoiceOver moves the insertion point, or selects whole items. Not during TeX entry, as only a click or a key puts it in.
    public override func setAccessibilitySelectedTextRange(_ range: NSRange) {
        guard texEntry == nil, range.location != NSNotFound else { return }
        var s = state
        let start = spoken.cursor(at: range.location)
        if range.length > 0 { s.select(from: start, to: spoken.cursor(at: NSMaxRange(range))) } else { s.setCursor(start) }
        state = s
    }

    public override func accessibilityString(for range: NSRange) -> String? {
        let text = spoken.text as NSString
        let start = min(max(range.location, 0), text.length)
        return text.substring(with: NSRange(location: start, length: min(max(range.length, 0), text.length - start)))
    }
    public override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        accessibilityString(for: range).map { NSAttributedString(string: $0) }
    }

    // The words are one line, also those of a pile.
    public override func accessibilityInsertionPointLineNumber() -> Int { 0 }
    public override func accessibilityLine(for index: Int) -> Int { 0 }
    public override func accessibilityRange(forLine line: Int) -> NSRange { accessibilityVisibleCharacterRange() }

    /// Where the words of `range` are on the screen: from the insertion point at its start to the one at its end.
    public override func accessibilityFrame(for range: NSRange) -> NSRect {
        let bars = [range.location, NSMaxRange(range)].map { at -> CGRect in
            let c = spoken.cursor(at: at)
            guard let f = row.frame(for: c.path), f.caretX.indices.contains(c.index) else { return caretRect }
            return viewRect(CGRect(x: f.caretX[c.index], y: Double(f.rect.minY), width: 0, height: Double(f.rect.height)))
        }
        return window?.convertToScreen(convert(bars[0].union(bars[1]), to: nil)) ?? .zero
    }

    /// Tells VoiceOver of an edit or a move, after each one.
    func postAccessibilityChanges() {
        let now = (state.equation, state.cursor, state.selectionStart)
        defer { lastPosted = now }
        let edited = lastPosted?.0 != now.0
        if edited { Self.postAccessibility(self, .valueChanged) }
        if edited || lastPosted?.1 != now.1 || lastPosted?.2 != now.2 { Self.postAccessibility(self, .selectedTextChanged) }
    }
    private var lastPosted: (Equation, Cursor, Cursor)?
    /// Tests replace it.
    static var postAccessibility: (EquationView, NSAccessibility.Notification) -> Void = { NSAccessibility.post(element: $0, notification: $1) }
}

/// The equation area: scrolls the equation view when the equation is wider or taller than the
/// window, as MathType's document view does (#155). Its clip view keeps the drawing inside the
/// area (#156).
@MainActor
public final class EquationScrollView: NSScrollView {
    public let equationView: EquationView

    public init(frame: NSRect, equationView: EquationView) {
        self.equationView = equationView
        super.init(frame: frame)
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        borderType = .noBorder
        drawsBackground = true
        backgroundColor = .white
        contentView.postsBoundsChangedNotifications = true
        equationView.frame = NSRect(origin: .zero, size: contentSize)
        documentView = equationView
        equationView.fitToContent()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// A resize: the equation view fills the new area (or more, for a big equation).
    public override func tile() {
        super.tile()
        equationView.fitToContent()
    }
}
