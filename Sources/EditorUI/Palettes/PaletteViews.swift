// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// Sizes and colors of the 6.x Mac toolbar (small toolbar size).
/// Measured roughly from the Mac 6.0 window picture (docs/reference/mathtype6-mac-ui.md section 1).
@MainActor
enum PaletteMetrics {
    static let margin: CGFloat = 3
    static let buttonSize = CGSize(width: 50, height: 22)
    static let buttonGap: CGFloat = 1
    static let rowGap: CGFloat = 1
    static let sectionGap: CGFloat = 4
    static let smallCell = CGSize(width: 25, height: 23)
    static let tabHeight: CGFloat = 19
    static let tabWidth: CGFloat = 56
    static let largeCellHeight: CGFloat = 38
    static let largeCellMinWidth: CGFloat = 40
    static let symbolCell = CGSize(width: 22, height: 21)
    static let templateCell = CGSize(width: 34, height: 30)

    static let iconSize: CGFloat = 15
    static let largeIconSize: CGFloat = 13

    static let border = NSColor(white: 0.62, alpha: 1)
    static let faceTop = NSColor(white: 0.99, alpha: 1)
    static let faceBottom = NSColor(white: 0.88, alpha: 1)
    static let hoverTop = NSColor(calibratedRed: 0.90, green: 0.94, blue: 1.0, alpha: 1)
    static let hoverBottom = NSColor(calibratedRed: 0.80, green: 0.87, blue: 0.97, alpha: 1)
    static let pressed = NSColor(white: 0.55, alpha: 1)
    static let tabSelectedTop = NSColor(calibratedRed: 0.72, green: 0.85, blue: 0.98, alpha: 1)
    static let tabSelectedBottom = NSColor(calibratedRed: 0.42, green: 0.66, blue: 0.93, alpha: 1)
    /// Aqua blue gloss of the selected tab, top to bottom.
    static let aquaBlue: [NSColor] = [
        NSColor(calibratedRed: 0.80, green: 0.90, blue: 1.00, alpha: 1),
        NSColor(calibratedRed: 0.60, green: 0.78, blue: 0.97, alpha: 1),
        NSColor(calibratedRed: 0.38, green: 0.62, blue: 0.93, alpha: 1),
        NSColor(calibratedRed: 0.55, green: 0.78, blue: 1.00, alpha: 1),
    ]
    static let aquaBorder = NSColor(calibratedRed: 0.25, green: 0.42, blue: 0.72, alpha: 1)
    /// The blue band under the tab strip, across the whole bar.
    static let tabBandHeight: CGFloat = 3
    static let tabBand = NSColor(calibratedRed: 0.45, green: 0.68, blue: 0.95, alpha: 1)

    /// Light gray Aqua pinstripe.
    static func drawPinstripe(_ rect: NSRect) {
        NSColor(white: 0.925, alpha: 1).setFill()
        rect.fill()
        NSColor(white: 0.895, alpha: 1).setFill()
        var y = floor(rect.minY)
        while y < rect.maxY {
            NSRect(x: rect.minX, y: y, width: rect.width, height: 1).fill()
            y += 2
        }
    }

    // Aqua (Mac OS X 10.4/10.5) bevel face: a glossy two-tone fill, a thin
    // mid-gray border and a white highlight inside the top and left edges.
    static let glossTop = NSColor(white: 1.0, alpha: 1)
    static let glossMid = NSColor(white: 0.965, alpha: 1)
    static let glossLow = NSColor(white: 0.90, alpha: 1)
    static let glossBottom = NSColor(white: 0.935, alpha: 1)
    static let highlight = NSColor(white: 1, alpha: 1)

    /// The colors of the glossy face, top to bottom, for a state.
    static func faceColors(hover: Bool) -> [NSColor] {
        hover ? [NSColor(calibratedRed: 0.93, green: 0.96, blue: 1.0, alpha: 1),
                 NSColor(calibratedRed: 0.88, green: 0.92, blue: 0.99, alpha: 1),
                 NSColor(calibratedRed: 0.80, green: 0.87, blue: 0.97, alpha: 1),
                 NSColor(calibratedRed: 0.85, green: 0.90, blue: 0.98, alpha: 1)]
              : [glossTop, glossMid, glossLow, glossBottom]
    }

    /// Fills `rect` (y up) with an Aqua gloss: the top half light, a crisp step
    /// at the middle, the bottom half darker and lighter again at the edge.
    static func drawGloss(_ rect: NSRect, _ c: [NSColor]) {
        let g = NSGradient(colorsAndLocations: (c[0], 0), (c[1], 0.5), (c[2], 0.5), (c[3], 1))
        g?.draw(in: rect, angle: -90)
    }

    static func drawBevel(_ rect: NSRect, hover: Bool, pressed isPressed: Bool) {
        let inner = rect.insetBy(dx: 1, dy: 1)
        if isPressed {
            pressed.setFill()
            rect.fill()
        } else {
            drawGloss(rect, faceColors(hover: hover))
            // White highlight on the top and left, inside the border.
            highlight.setFill()
            NSRect(x: inner.minX, y: inner.maxY - 1, width: inner.width, height: 1).fill()
            NSRect(x: inner.minX, y: inner.minY, width: 1, height: inner.height).fill()
        }
        border.setStroke()
        let p = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
        p.lineWidth = 1
        p.stroke()
    }
}

/// The keyboard focus ring of a toolbar button or cell (#354).
@MainActor
private func drawKeyFocusRing(_ bounds: NSRect) {
    NSColor.keyboardFocusIndicatorColor.setStroke()
    let ring = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
    ring.lineWidth = 2
    ring.stroke()
}

/// One clickable cell: a bar cell or a popup grid cell.
@MainActor
final class PaletteCellView: NSView {
    enum Look { case bar, grid }

    let item: PaletteItem
    let look: Look
    let pointSize: CGFloat
    var onPick: ((PaletteItem) -> Void)?
    var onHover: ((PaletteItem?) -> Void)?
    private(set) var isHovered = false { didSet { needsDisplay = true } }
    private var isPressed = false { didSet { needsDisplay = true } }
    /// The keyboard is on this cell (#354).
    var isKeyFocused = false { didSet { needsDisplay = true } }
    private var hoverArea: NSTrackingArea?

    init(item: PaletteItem, look: Look, frame: NSRect, pointSize: CGFloat = PaletteMetrics.iconSize,
         shortcuts: KeyBindingTable = .standard) {
        self.item = item
        self.look = look
        self.pointSize = pointSize
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(item.name)
        showShortcut(shortcuts)
    }

    func showShortcut(_ table: KeyBindingTable) {
        toolTip = PaletteShortcuts.label(for: item, table: table)
        setAccessibilityHelp(toolTip)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Only our own area: AppKit keeps tooltip tracking in the same list.
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; onHover?(item) }
    override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false; onHover?(nil) }
    override func mouseDown(with event: NSEvent) { isPressed = true }
    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        if inside { EditorSpeed.clicked(event) { pick() } }
    }

    func pick() { onPick?(item) }

    override func accessibilityPerformPress() -> Bool { pick(); return true }

    override func draw(_ dirtyRect: NSRect) {
        switch look {
        case .bar:
            PaletteMetrics.drawBevel(bounds, hover: isHovered, pressed: isPressed)
        case .grid:
            if isHovered || isPressed {
                (isPressed ? PaletteMetrics.pressed : PaletteMetrics.hoverBottom).setFill()
                bounds.fill()
            }
        }
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        PaletteIconRenderer.draw(item.icon, in: bounds.insetBy(dx: 2, dy: 2), pointSize: pointSize, ctx: ctx)
        if isKeyFocused { drawKeyFocusRing(bounds) }
    }
}

/// A toolbar button that opens a palette popup.
@MainActor
final class PaletteButton: NSView {
    let palette: Palette
    var onOpen: ((PaletteButton) -> Void)?
    var isOpen = false { didSet { needsDisplay = true } }
    /// The keyboard is on this button (#354).
    var isKeyFocused = false { didSet { needsDisplay = true } }
    private var isHovered = false { didSet { needsDisplay = true } }
    private var hoverArea: NSTrackingArea?

    init(palette: Palette, frame: NSRect) {
        self.palette = palette
        super.init(frame: frame)
        toolTip = palette.name
        setAccessibilityElement(true)
        setAccessibilityRole(.menuButton)
        setAccessibilityLabel(palette.name)
        setAccessibilityIdentifier("palette." + palette.id)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Only our own area: AppKit keeps tooltip tracking in the same list.
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) { EditorSpeed.clicked(event) { onOpen?(self) } }
    override func accessibilityPerformPress() -> Bool { onOpen?(self); return true }

    override func draw(_ dirtyRect: NSRect) {
        PaletteMetrics.drawBevel(bounds, hover: isHovered && !isOpen, pressed: isOpen)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // The face sits a bit left; a small triangle at the right says "popup".
        let faceRect = NSRect(x: 3, y: 2, width: bounds.width - 11, height: bounds.height - 4)
        PaletteIconRenderer.draw(palette.face, in: faceRect,
                                 pointSize: palette.kind == .symbol ? PaletteMetrics.iconSize : 17, ctx: ctx)
        let t = NSBezierPath()
        let x = bounds.maxX - 7, y = bounds.midY - 1.5
        t.move(to: NSPoint(x: x, y: y + 3)); t.line(to: NSPoint(x: x + 4, y: y + 3)); t.line(to: NSPoint(x: x + 2, y: y)); t.close()
        NSColor(white: 0.3, alpha: 1).setFill()
        t.fill()
        if isKeyFocused { drawKeyFocusRing(bounds) }
    }
}

/// The grid that a palette button opens: a borderless panel below the button.
@MainActor
final class PalettePopup: NSPanel {
    let palette: Palette
    private(set) var cells: [PaletteCellView] = []
    private var monitors: [Any] = []
    var onClose: (() -> Void)?
    /// Between `show` and `dismiss`.
    private(set) var isOpen = false
    /// The cell the keyboard is on (#354); nil when the popup was opened with the mouse.
    private(set) var focusedIndex: Int?

    init(palette: Palette, shortcuts: KeyBindingTable = .standard, onPick: @escaping (PaletteItem) -> Void, onHover: @escaping (PaletteItem?) -> Void) {
        self.palette = palette
        let cell = palette.kind == .symbol ? PaletteMetrics.symbolCell : PaletteMetrics.templateCell
        let cols = max(1, palette.columns)
        let rows = (palette.items.count + cols - 1) / cols
        let pad: CGFloat = 3
        let size = NSSize(width: CGFloat(cols) * cell.width + 2 * pad, height: CGFloat(rows) * cell.height + 2 * pad)
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .popUpMenu
        hasShadow = true
        isOpaque = true
        backgroundColor = .white
        becomesKeyOnlyIfNeeded = true
        appearance = NSAppearance(named: .aqua)
        let content = PopupContentView(frame: NSRect(origin: .zero, size: size))
        contentView = content
        for (i, item) in palette.items.enumerated() {
            let r = i / cols, c = i % cols
            let frame = NSRect(x: pad + CGFloat(c) * cell.width,
                               y: size.height - pad - CGFloat(r + 1) * cell.height,
                               width: cell.width, height: cell.height)
            let v = PaletteCellView(item: item, look: .grid, frame: frame,
                                    pointSize: palette.kind == .symbol ? 14 : 20, shortcuts: shortcuts)
            v.onPick = { [weak self] item in self?.dismiss(); onPick(item) }
            v.onHover = onHover
            content.addSubview(v)
            cells.append(v)
        }
        setAccessibilityLabel(palette.name)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Shows the panel with its top-left corner at `point` (screen coordinates).
    func show(topLeft point: NSPoint, parent: NSWindow) {
        // Keep the grid on the screen.
        var p = point
        if let screen = parent.screen?.visibleFrame {
            p.x = min(max(p.x, screen.minX), screen.maxX - frame.width)
            p.y = max(p.y, screen.minY + frame.height)
        }
        setFrameTopLeftPoint(p)
        isOpen = true
        Presentation.presenter.showChild(self, of: parent)
        // Close on a click elsewhere, on Esc, or when the app loses focus.
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] e in
            let isKey = e.type == .keyDown
            let isEscape = isKey && e.keyCode == KeyCodes.escape
            let inPopup = e.window === self
            let swallow = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                if isEscape { self.dismiss(); return true }
                if !isKey && !inPopup { self.dismiss() }
                return false
            }
            return swallow ? nil : e
        } as Any)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        } as Any)
    }

    /// Puts the keyboard on cell `index` (nil: none), as Cmd+F5/F6 then Return does (#354).
    func focus(_ index: Int?) {
        if let i = focusedIndex, cells.indices.contains(i) { cells[i].isKeyFocused = false }
        focusedIndex = index.flatMap { cells.indices.contains($0) ? $0 : nil }
        if let i = focusedIndex { cells[i].isKeyFocused = true }
    }

    /// Moves the keyboard by `dx` cells and `dy` rows in the grid; it stops at the edges.
    func moveFocus(dx: Int, dy: Int) {
        guard let i = focusedIndex else { return }
        let cols = max(1, palette.columns)
        let row = i / cols + dy, col = i % cols + dx
        let j = row * cols + col
        guard col >= 0, col < cols, row >= 0, cells.indices.contains(j) else { return }
        focus(j)
    }

    /// The cell the keyboard is on.
    var focusedCell: PaletteCellView? { focusedIndex.map { cells[$0] } }

    func dismiss() {
        guard isOpen else { return }
        isOpen = false
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        parent?.removeChildWindow(self)
        orderOut(nil)
        onClose?()
    }
}

/// White popup background with a thin gray border.
private final class PopupContentView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        NSColor(white: 0.75, alpha: 1).setStroke()
        NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }
}

/// The row of tabs above the tabbed bar.
@MainActor
final class TabStripView: NSView {
    let names: [String]
    var selected = 0 { didSet { needsDisplay = true; onSelect?(selected) } }
    var onSelect: ((Int) -> Void)?

    init(names: [String], frame: NSRect) {
        self.names = names
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel("Tabs")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func tabRect(_ i: Int) -> NSRect {
        NSRect(x: CGFloat(i) * (PaletteMetrics.tabWidth - 1), y: 0, width: PaletteMetrics.tabWidth, height: bounds.height)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = names.indices.first(where: { tabRect($0).contains(p) }), i != selected {
            EditorSpeed.clicked(event) { selected = i }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = NSFont.systemFont(ofSize: 11)
        for i in names.indices where i != selected { drawTab(i, font: font) }
        drawTab(selected, font: font)
    }

    /// The outline of a tab: rounded top corners, open bottom (y up).
    static func tabPath(_ r: NSRect, radius: CGFloat = 4) -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: r.minX, y: r.minY))
        p.line(to: NSPoint(x: r.minX, y: r.maxY - radius))
        p.appendArc(withCenter: NSPoint(x: r.minX + radius, y: r.maxY - radius), radius: radius, startAngle: 180, endAngle: 90, clockwise: true)
        p.line(to: NSPoint(x: r.maxX - radius, y: r.maxY))
        p.appendArc(withCenter: NSPoint(x: r.maxX - radius, y: r.maxY - radius), radius: radius, startAngle: 90, endAngle: 0, clockwise: true)
        p.line(to: NSPoint(x: r.maxX, y: r.minY))
        return p
    }

    private func drawTab(_ i: Int, font: NSFont) {
        let isSel = i == selected
        // Unselected tabs stop above the blue band; the selected one runs into it.
        let band = PaletteMetrics.tabBandHeight
        var r = tabRect(i).insetBy(dx: 0.5, dy: 0)
        r.origin.y = isSel ? 0 : band
        r.size.height = bounds.height - r.minY - 0.5
        let outline = Self.tabPath(r)
        let fill = outline.copy() as! NSBezierPath
        fill.close()
        NSGraphicsContext.saveGraphicsState()
        fill.addClip()
        PaletteMetrics.drawGloss(r, isSel ? PaletteMetrics.aquaBlue : PaletteMetrics.faceColors(hover: false))
        NSGraphicsContext.restoreGraphicsState()
        (isSel ? PaletteMetrics.aquaBorder : PaletteMetrics.border).setStroke()
        outline.lineWidth = 1
        outline.stroke()
        let s = NSAttributedString(string: names[i], attributes: [
            .font: font, .foregroundColor: NSColor.black,
        ])
        let sz = s.size()
        s.draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2 + (isSel ? 1 + band / 2 : 1)))
    }

    override func accessibilityValue() -> Any? { names[selected] }

    // MARK: Accessibility (#160)

    /// One radio button per tab, with its name, that AXPress brings to the front.
    private(set) lazy var tabElements: [TabElement] = names.indices.map { TabElement(strip: self, index: $0) }

    override func accessibilityChildren() -> [Any]? { tabElements }
    override func accessibilityTabs() -> [Any]? { tabElements }
    override func accessibilityContents() -> [Any]? { tabElements }

    /// A tab for Accessibility: AXRadioButton with the tab name, value 1 when it is in front.
    /// Accessibility calls come on the main thread.
    final class TabElement: NSAccessibilityElement {
        weak var strip: TabStripView?
        let index: Int

        @MainActor
        init(strip: TabStripView, index: Int) {
            self.strip = strip
            self.index = index
            super.init()
            setAccessibilityRole(.radioButton)
            setAccessibilityParent(strip)
            setAccessibilityIdentifier("tab.\(index + 1)")
            setAccessibilityLabel(strip.names[index])
            setAccessibilityTitle(strip.names[index])
        }

        /// Runs `body` with the strip and the tab index on the main actor (where AppKit calls).
        private func onMain<T: Sendable>(_ body: @MainActor (TabStripView, Int) -> T?) -> T? {
            guard let strip else { return nil }
            let i = index
            return MainActor.assumeIsolated { body(strip, i) }
        }

        override func accessibilityValue() -> Any? {
            let v: Int? = onMain { s, i in s.selected == i ? 1 : 0 }
            return v
        }
        override func isAccessibilitySelected() -> Bool { onMain { s, i in s.selected == i } ?? false }
        override func isAccessibilityEnabled() -> Bool { true }

        override func accessibilityFrame() -> NSRect {
            onMain { s, i in s.window.map { $0.convertToScreen(s.convert(s.tabRect(i), to: nil)) } } ?? .zero
        }

        override func accessibilityPerformPress() -> Bool {
            onMain { s, i in
                if s.selected != i { s.selected = i }
                return true
            } ?? false
        }
    }
}

/// Workspace Preferences > Toolbar size (#249): Small (default), Medium, Large (M5 p.13). The
/// scale comes from the DM toolbar-sizes picture: palette buttons about 50, 68 and 85 px wide.
public enum ToolbarSize: String, Codable, CaseIterable, Sendable {
    case small, medium, large

    public var title: String { rawValue.capitalized }
    public var scale: CGFloat {
        switch self {
        case .small: 1
        case .medium: 68.0 / 50
        case .large: 85.0 / 50
        }
    }
}

/// The five parts of the toolbar that View shows or hides (docs/reference/mathtype6-mac-ui.md
/// sections 1 and 4), in toolbar order.
public enum ToolbarPart: String, CaseIterable, Codable, Sendable {
    case symbolPalettes, templatePalettes, smallBar, largeTabbedBar, smallTabbedBar

    /// The View menu item title.
    public var title: String {
        switch self {
        case .symbolPalettes: "Symbol Palettes"
        case .templatePalettes: "Template Palettes"
        case .smallBar: "Small Bar"
        case .largeTabbedBar: "Large Tabbed Bar"
        case .smallTabbedBar: "Small Tabbed Bar"
        }
    }

    /// The View menu key, with Cmd+Option (reference section 4).
    public var key: String {
        switch self {
        case .symbolPalettes: "k"
        case .templatePalettes: "t"
        case .smallBar: "f"
        case .largeTabbedBar: "l"
        case .smallTabbedBar: "s"
        }
    }
}

/// The whole 6.x toolbar: palette rows 1 and 2, the small bar, the tabs and
/// the large and small tabbed bars. `parts` says which of them show.
@MainActor
public final class PaletteToolbarView: NSView {
    /// A pick from any palette or bar.
    public var onPick: ((PaletteItem) -> Void)?
    /// Where a pick came from: a palette ID, `small_bar` or `tabbed_bar` (#322: counted per
    /// source, never which item). Called before `onPick`.
    public var onPickSource: ((String) -> Void)?
    /// A palette or a tab is about to open (`EditorSpeed`), never which one.
    var onPanel: (() -> Void)?
    /// The item under the mouse (nil when the mouse leaves), for the status bar.
    public var onHover: ((PaletteItem?) -> Void)?

    /// The editor's keys, for the tooltips (#507: Customize Keyboard changes them).
    public var shortcuts: KeyBindingTable = .standard {
        didSet { for c in barCells + tabCells { c.showShortcut(shortcuts) } }
    }

    public let tabs: [BarTab]
    private(set) var buttons: [PaletteButton] = []
    private(set) var barCells: [PaletteCellView] = []
    private(set) var tabCells: [PaletteCellView] = []
    /// The cells of the large and of the small tabbed bar (both are in `tabCells`).
    private var largeTabCells: [PaletteCellView] = []
    private var smallTabCells: [PaletteCellView] = []
    /// The tab row; nil when both tabbed bars are hidden.
    private(set) var tabStrip: TabStripView?
    private(set) var openPopup: PalettePopup?
    private var tabBarTop: CGFloat = 0
    private var selectedTabIndex = 0

    /// Where the keyboard is in the toolbar (#354): a part and the button or cell in it.
    public struct KeyboardFocus: Hashable, Sendable {
        public var part: ToolbarPart
        public var index: Int
    }
    /// Nil: the keyboard is in the equation.
    public private(set) var keyboardFocus: KeyboardFocus?
    /// A key the toolbar does not use while it has the keyboard, for the editor's shortcuts
    /// (true: a key equivalent). Returns true when the key was used.
    public var onKeyFromToolbar: ((NSEvent, Bool) -> Bool)?
    /// Esc, or the part with the keyboard went away: the keyboard goes back to the equation.
    public var onEndKeyboardFocus: (() -> Void)?

    /// Called when a tab comes to the front (a click, AXPress or `selectTab`).
    public var onSelectTab: ((Int) -> Void)?

    /// The parts that show. A change lays the toolbar out again; the caller sets the frame
    /// to `preferredHeight`.
    public var parts: Set<ToolbarPart> = Set(ToolbarPart.allCases) {
        didSet { if parts != oldValue { rebuild() } }
    }

    public override var isFlipped: Bool { true }

    /// Toolbar size (#249): the toolbar draws its Small layout this many times bigger. Its
    /// bounds stay in Small points, so the layout code is the same for every size.
    public var scale: CGFloat = 1 {
        didSet { if scale != oldValue { setFrameSize(frame.size) } }
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        setBoundsSize(NSSize(width: newSize.width / scale, height: newSize.height / scale))
    }

    public init(width: CGFloat = 520) {
        tabs = PaletteCatalog.tabs
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: Self.height))
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel("Palettes")
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Height with every part.
    static var height: CGFloat { height(for: Set(ToolbarPart.allCases)) }

    /// Height with `parts` showing (0 with none).
    static func height(for parts: Set<ToolbarPart>) -> CGFloat {
        guard !parts.isEmpty else { return 0 }
        let m = PaletteMetrics.self
        var h = m.margin
        let rows = [ToolbarPart.symbolPalettes, .templatePalettes].filter(parts.contains).count
        if rows > 0 { h += CGFloat(rows) * m.buttonSize.height + CGFloat(rows - 1) * m.rowGap + m.sectionGap }
        if parts.contains(.smallBar) { h += m.smallCell.height + m.sectionGap }
        let large = parts.contains(.largeTabbedBar), small = parts.contains(.smallTabbedBar)
        if large || small {
            h += m.tabHeight
            if large { h += m.largeCellHeight }
            if large && small { h += m.rowGap }
            if small { h += m.smallCell.height }
        } else {
            h -= m.sectionGap
        }
        return h + m.margin + 1
    }

    /// Height for the parts that show now, at the toolbar size.
    public var preferredHeight: CGFloat { Self.height(for: parts) * scale }

    /// Width the rows need.
    static var minimumWidth: CGFloat {
        let m = PaletteMetrics.self
        return 2 * m.margin + 10 * m.buttonSize.width + 9 * m.buttonGap
    }

    /// The toolbar takes the keyboard only for Cmd+F5..F9 (#354); clicks leave it in the equation.
    public override var acceptsFirstResponder: Bool { keyboardFocus != nil }

    private func rebuild() {
        closePopup()
        subviews.forEach { $0.removeFromSuperview() }
        buttons = []
        barCells = []
        tabCells = []
        largeTabCells = []
        smallTabCells = []
        tabStrip = nil
        build()
        needsDisplay = true
        refreshKeyboardFocus()
    }

    private func build() {
        let m = PaletteMetrics.self
        var y = m.margin
        var rows = 0
        for (part, palettes) in [(ToolbarPart.symbolPalettes, PaletteCatalog.symbolPalettes),
                                 (.templatePalettes, PaletteCatalog.templatePalettes)] where parts.contains(part) {
            for (i, p) in palettes.enumerated() {
                let b = PaletteButton(palette: p, frame: NSRect(x: m.margin + CGFloat(i) * (m.buttonSize.width + m.buttonGap),
                                                                y: y, width: m.buttonSize.width, height: m.buttonSize.height))
                b.onOpen = { [weak self] in self?.toggle($0) }
                addSubview(b)
                buttons.append(b)
            }
            y += m.buttonSize.height + m.rowGap
            rows += 1
        }
        if rows > 0 { y += m.sectionGap - m.rowGap }
        if parts.contains(.smallBar) {
            for (i, item) in PaletteCatalog.smallBar.enumerated() {
                let c = cell(item, NSRect(x: m.margin + CGFloat(i) * (m.smallCell.width - 1), y: y,
                                          width: m.smallCell.width, height: m.smallCell.height), source: "small_bar")
                barCells.append(c)
            }
            y += m.smallCell.height + m.sectionGap
        }
        guard parts.contains(.largeTabbedBar) || parts.contains(.smallTabbedBar) else { return }
        let strip = TabStripView(names: tabs.map(\.name),
                                 frame: NSRect(x: m.margin + 2, y: y, width: CGFloat(tabs.count) * m.tabWidth, height: m.tabHeight))
        strip.selected = selectedTabIndex
        strip.onSelect = { [weak self] in self?.onPanel?(); self?.showTab($0); self?.onSelectTab?($0) }
        addSubview(strip)
        tabStrip = strip
        tabBarTop = y + m.tabHeight
        showTab(selectedTabIndex)
    }

    private func cell(_ item: PaletteItem, _ frame: NSRect, pointSize: CGFloat = PaletteMetrics.iconSize,
                      source: String = "tabbed_bar") -> PaletteCellView {
        let c = PaletteCellView(item: item, look: .bar, frame: frame, pointSize: pointSize, shortcuts: shortcuts)
        c.onPick = { [weak self] in
            self?.onPickSource?(source)
            self?.onPick?($0)
        }
        c.onHover = { [weak self] in self?.onHover?($0) }
        addSubview(c)
        return c
    }

    /// Brings tab `index` to the front: fills the large and small tabbed bars that show.
    func showTab(_ index: Int) {
        let m = PaletteMetrics.self
        selectedTabIndex = index
        tabCells.forEach { $0.removeFromSuperview() }
        tabCells = []
        largeTabCells = []
        smallTabCells = []
        let tab = tabs[index]
        var y = tabBarTop
        if parts.contains(.largeTabbedBar) {
            var x = m.margin
            for item in tab.large {
                let natural = PaletteIconRenderer.naturalSize(item.icon, pointSize: m.largeIconSize)
                let w = max(m.largeCellMinWidth, ceil(natural.width) + 8)
                largeTabCells.append(cell(item, NSRect(x: x, y: y, width: w, height: m.largeCellHeight),
                                          pointSize: m.largeIconSize))
                x += w - 1
            }
            y += m.largeCellHeight + m.rowGap
        }
        if parts.contains(.smallTabbedBar) {
            var x2 = m.margin
            for item in tab.small {
                let natural = PaletteIconRenderer.naturalSize(item.icon, pointSize: m.iconSize)
                let w = max(m.smallCell.width, ceil(natural.width) + 6)
                smallTabCells.append(cell(item, NSRect(x: x2, y: y, width: w, height: m.smallCell.height)))
                x2 += w - 1
            }
        }
        tabCells = largeTabCells + smallTabCells
        needsDisplay = true
        refreshKeyboardFocus()
    }

    var selectedTab: Int { selectedTabIndex }

    func selectTab(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        if let tabStrip { tabStrip.selected = i } else { selectedTabIndex = i; onSelectTab?(i) }
    }

    private func toggle(_ button: PaletteButton) {
        let wasOpen = openPopup?.palette == button.palette
        openPopup?.dismiss()
        guard !wasOpen, let window else { return }
        onPanel?()
        let id = button.palette.id
        let popup = PalettePopup(palette: button.palette, shortcuts: shortcuts,
                                 onPick: { [weak self] in
                                     self?.onPickSource?(id)
                                     self?.onPick?($0)
                                 },
                                 onHover: { [weak self] in self?.onHover?($0) })
        popup.onClose = { [weak self, weak button, weak popup] in
            button?.isOpen = false
            if let self, self.openPopup === popup { self.openPopup = nil; self.onHover?(nil) }
        }
        let r = window.convertToScreen(button.convert(button.bounds, to: nil))
        button.isOpen = true
        openPopup = popup
        popup.show(topLeft: NSPoint(x: r.minX, y: r.minY), parent: window)
    }

    func closePopup() { openPopup?.dismiss() }

    // MARK: Keyboard focus (#354)

    /// The buttons or cells of a part, left to right (empty when the part does not show).
    private func elements(_ part: ToolbarPart) -> [NSView] {
        switch part {
        case .symbolPalettes: buttons.filter { $0.palette.kind == .symbol }
        case .templatePalettes: buttons.filter { $0.palette.kind == .template }
        case .smallBar: barCells
        case .largeTabbedBar: largeTabCells
        case .smallTabbedBar: smallTabCells
        }
    }

    /// Cmd+F5..F9: the keyboard goes to the first button or cell of `part`. False when the part
    /// does not show (View menu), the toolbar is hidden, or the part is empty (an empty tab).
    @discardableResult
    public func beginKeyboardFocus(_ part: ToolbarPart) -> Bool {
        guard let window, !isHiddenOrHasHiddenAncestor, parts.contains(part), !elements(part).isEmpty else { return false }
        closePopup()
        keyboardFocus = KeyboardFocus(part: part, index: 0)
        refreshKeyboardFocus()
        if window.firstResponder !== self { window.makeFirstResponder(self) }
        return true
    }

    /// Draws the focus ring on the focused element only, keeps the index in range, and shows the
    /// item's name and shortcut in the status bar, as the mouse does.
    private func refreshKeyboardFocus() {
        for v in buttons { v.isKeyFocused = false }
        for v in barCells + tabCells { v.isKeyFocused = false }
        guard var focus = keyboardFocus else { return }
        let items = elements(focus.part)
        guard !items.isEmpty else {
            keyboardFocus = nil
            onHover?(nil)
            onEndKeyboardFocus?()
            return
        }
        focus.index = min(focus.index, items.count - 1)
        keyboardFocus = focus
        switch items[focus.index] {
        case let b as PaletteButton: b.isKeyFocused = true; onHover?(nil)
        case let c as PaletteCellView: c.isKeyFocused = true; onHover?(c.item)
        default: break
        }
    }

    private func moveKeyboardFocus(by delta: Int) {
        guard var focus = keyboardFocus else { return }
        let count = elements(focus.part).count
        focus.index = ((focus.index + delta) % count + count) % count // wraps (best guess)
        keyboardFocus = focus
        refreshKeyboardFocus()
    }

    /// Up and Down go to the part above or below that shows (best guess: M5 names only
    /// "arrows move").
    private func moveKeyboardFocusToPart(by delta: Int) {
        guard let focus = keyboardFocus else { return }
        let shown = ToolbarPart.allCases.filter { parts.contains($0) && !elements($0).isEmpty }
        guard let i = shown.firstIndex(of: focus.part), shown.indices.contains(i + delta) else { return }
        keyboardFocus = KeyboardFocus(part: shown[i + delta], index: focus.index)
        refreshKeyboardFocus()
    }

    /// Return: a palette button opens its grid with the keyboard on the first cell; a cell inserts.
    private func activateKeyboardFocus() {
        guard let focus = keyboardFocus else { return }
        switch elements(focus.part)[focus.index] {
        case let b as PaletteButton:
            toggle(b)
            openPopup?.focus(0)
            if let item = openPopup?.focusedCell?.item { onHover?(item) }
        case let c as PaletteCellView:
            c.pick()
        default: break
        }
    }

    public override func keyDown(with event: NSEvent) {
        guard keyboardFocus != nil else { super.keyDown(with: event); return }
        let plain = KeyStroke.Modifiers(event.modifierFlags).isEmpty
        if plain, let popup = openPopup, popup.focusedIndex != nil {
            switch event.keyCode {
            case KeyCodes.leftArrow: popup.moveFocus(dx: -1, dy: 0)
            case KeyCodes.rightArrow: popup.moveFocus(dx: 1, dy: 0)
            case KeyCodes.upArrow: popup.moveFocus(dx: 0, dy: -1)
            case KeyCodes.downArrow: popup.moveFocus(dx: 0, dy: 1)
            case KeyCodes.returnKey, KeyCodes.keypadEnter: popup.focusedCell?.pick(); return
            case KeyCodes.escape: popup.dismiss(); refreshKeyboardFocus(); return
            default: leaveForKey(event); return
            }
            if let item = popup.focusedCell?.item { onHover?(item) }
            return
        }
        guard plain else { leaveForKey(event); return }
        switch event.keyCode {
        case KeyCodes.leftArrow: moveKeyboardFocus(by: -1)
        case KeyCodes.rightArrow: moveKeyboardFocus(by: 1)
        case KeyCodes.upArrow: moveKeyboardFocusToPart(by: -1)
        case KeyCodes.downArrow: moveKeyboardFocusToPart(by: 1)
        case KeyCodes.returnKey, KeyCodes.keypadEnter: activateKeyboardFocus()
        case KeyCodes.escape: onEndKeyboardFocus?()
        default: leaveForKey(event)
        }
    }

    /// Any other key is the editor's: a shortcut (Cmd+F5..F10 keep the keyboard here), or typing,
    /// which goes back to the equation.
    private func leaveForKey(_ event: NSEvent) {
        closePopup()
        if onKeyFromToolbar?(event, false) != true { AlertSound.play() }
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard keyboardFocus != nil, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        return onKeyFromToolbar?(event, true) ?? false
    }

    public override func resignFirstResponder() -> Bool {
        keyboardFocus = nil
        closePopup()
        refreshKeyboardFocus()
        onHover?(nil)
        return true
    }

    public override func draw(_ dirtyRect: NSRect) {
        PaletteMetrics.drawPinstripe(bounds)
        if tabStrip != nil {
            // The Aqua blue band under the tabs, across the bar (the selected tab runs into it).
            let band = PaletteMetrics.tabBandHeight
            PaletteMetrics.tabBand.setFill()
            NSRect(x: 0, y: tabBarTop - band, width: bounds.width, height: band).fill()
            PaletteMetrics.aquaBorder.setFill()
            NSRect(x: 0, y: tabBarTop - 1, width: bounds.width, height: 1).fill()
        }
        // The bottom edge.
        PaletteMetrics.border.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }
}
