import AppKit
import MathCore
import MathExport
import MathLayout

/// Shows the equation at a zoom, with a blinking insertion point, and takes
/// keyboard input through NSTextInputClient.
@MainActor
public final class EquationView: NSView, @preconcurrency NSTextInputClient, NSMenuItemValidation {
    public private(set) var state = EditorState() {
        didSet { relayout() }
    }
    /// 2 = 200%, the MathType default.
    public var zoom: CGFloat = 2 { didSet { needsDisplay = true } }
    /// Space from the window edge to the equation, in screen points.
    public var margin = CGPoint(x: 16, y: 16)
    public var layoutEngine = LinearLayout() { didSet { relayout() } }
    /// Called after each edit or caret move.
    public var onChange: ((EquationView) -> Void)?
    /// Called by Edit > Copy.
    public var onCopy: ((EquationPDF) -> Void)?

    public private(set) var row: RowLayout
    public private(set) var caretVisible = true
    private var blinkTimer: Timer?
    public static let blinkInterval: TimeInterval = 0.53

    public override init(frame: NSRect) {
        row = LinearLayout().layout(Slot())
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.textArea)
        setAccessibilityLabel("Equation")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public func load(_ equation: Equation) { state = EditorState(equation: equation) }

    // MARK: Geometry

    /// Baseline origin of the equation in view coordinates (y up, top-left anchored).
    public var baselineOrigin: CGPoint {
        CGPoint(x: margin.x, y: bounds.height - margin.y - CGFloat(row.ascent) * zoom)
    }

    /// The insertion point bar in view coordinates: the height of the slot.
    public var caretRect: CGRect {
        let o = baselineOrigin
        let x = o.x + CGFloat(row.caretX[state.cursor.index]) * zoom
        return CGRect(x: x.rounded(.down), y: o.y - CGFloat(row.descent) * zoom,
                      width: 1, height: CGFloat(row.ascent + row.descent) * zoom)
    }

    /// Gap index for a point in view coordinates.
    public func index(at point: CGPoint) -> Int {
        row.hitTest(x: Double((point.x - baselineOrigin.x) / zoom))
    }

    private func relayout() {
        row = layoutEngine.layout(state.currentSlot)
        restartBlink()
        needsDisplay = true
        onChange?(self)
    }

    // MARK: Drawing

    public override var isOpaque: Bool { true }

    public override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        dirtyRect.fill()
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let o = baselineOrigin
        ctx.saveGState()
        ctx.translateBy(x: o.x, y: o.y)
        ctx.scaleBy(x: zoom, y: zoom)
        Renderer.draw(row, in: ctx, at: .zero)
        ctx.restoreGState()
        if caretVisible && isActiveFirstResponder {
            NSColor.black.setFill()
            caretRect.fill()
        }
    }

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
        setNeedsDisplay(caretRect.insetBy(dx: -2, dy: -2))
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { blinkTimer?.invalidate(); blinkTimer = nil } else { restartBlink() }
    }

    // MARK: Responder

    public override var acceptsFirstResponder: Bool { true }

    public override func becomeFirstResponder() -> Bool {
        restartBlink(); needsDisplay = true; return true
    }

    public override func resignFirstResponder() -> Bool {
        needsDisplay = true; return true
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        state.setCursor(index: index(at: convert(event.locationInWindow, from: nil)))
    }

    /// MathType shortcuts and key sequences (Cmd+T…, Cmd+G…).
    public let keys = EditorKeyHandler()

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleKey(event) || super.performKeyEquivalent(with: event)
    }

    public override func keyDown(with event: NSEvent) {
        if !handleKey(event) { interpretKeyEvents([event]) } // NSTextInputClient path
    }

    /// Shortcut path. Returns true if the event was consumed.
    private func handleKey(_ event: NSEvent) -> Bool {
        // performKeyEquivalent reaches every view in the window; only the focused one handles keys.
        guard window?.firstResponder === self else { return false }
        let result = keys.handle(event)
        onChange?(self) // shows or clears the pending prefix
        switch result {
        case .command(let c): perform(c); return true
        case .prefixPending: return true
        case .cancelled: NSSound.beep(); return true
        case .passThrough: return false
        }
    }

    /// Runs a shortcut command. M1 executes Greek characters; the template,
    /// style, size, nudge and space commands come in later milestones and do nothing yet.
    @discardableResult
    public func perform(_ command: EditorCommand) -> Bool {
        switch command {
        case .greekCharacter(let c):
            var s = state
            guard s.insert(text: String(c)) else { return false }
            state = s
            return true
        default:
            return false
        }
    }

    /// Applies one edit command (also the entry point for tests).
    @discardableResult
    public func perform(_ command: EditCommand) -> Bool {
        var s = state
        guard s.apply(command) else { NSSound.beep(); return false }
        state = s
        return true
    }

    // MARK: Edit menu

    @objc public func copy(_ sender: Any?) {
        guard !state.equation.root.items.isEmpty,
              let pdf = try? PDFWriter.make(state.equation, layout: layoutEngine) else {
            NSSound.beep()
            return
        }
        onCopy?(pdf)
    }

    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(copy(_:)) { return !state.equation.root.items.isEmpty }
        return true
    }

    // MARK: NSTextInputClient

    public func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        var s = state
        if s.insert(text: text) { state = s }
    }

    public override func doCommand(by selector: Selector) {
        let map: [Selector: EditCommand] = [
            #selector(deleteBackward(_:)): .deleteBackward,
            #selector(deleteForward(_:)): .deleteForward,
            #selector(moveLeft(_:)): .moveLeft,
            #selector(moveRight(_:)): .moveRight,
            #selector(moveToBeginningOfLine(_:)): .moveHome,
            #selector(moveToLeftEndOfLine(_:)): .moveHome,
            #selector(scrollToBeginningOfDocument(_:)): .moveHome, // Home key
            #selector(moveToEndOfLine(_:)): .moveEnd,
            #selector(moveToRightEndOfLine(_:)): .moveEnd,
            #selector(scrollToEndOfDocument(_:)): .moveEnd, // End key
        ]
        if let command = map[selector] { perform(command) } else { super.doCommand(by: selector) }
    }

    public func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {}
    public func unmarkText() {}
    public func selectedRange() -> NSRange { NSRange(location: state.cursor.index, length: 0) }
    public func markedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
    public func hasMarkedText() -> Bool { false }
    public func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    public func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    public func characterIndex(for point: NSPoint) -> Int {
        guard let window else { return NSNotFound }
        return index(at: convert(window.convertPoint(fromScreen: point), from: nil))
    }
    public func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        window?.convertToScreen(convert(caretRect, to: nil)) ?? .zero
    }

    // MARK: Accessibility

    public override func accessibilityValue() -> Any? {
        String(String.UnicodeScalarView(state.equation.root.items.compactMap { $0.char?.scalar }))
    }
}
