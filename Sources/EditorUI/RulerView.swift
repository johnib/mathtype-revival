// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// Kinds of tab stops on the ruler (MathType 6: left, center, right, relational, decimal).
public enum TabStopKind: String, CaseIterable, Hashable, Sendable {
    case left, center, right, relational, decimal

    public var displayName: String {
        switch self {
        case .left: "Left tab"
        case .center: "Center tab"
        case .right: "Right tab"
        case .relational: "Relational tab"
        case .decimal: "Decimal tab"
        }
    }
}

/// Workspace Preferences > Ruler units (DL7, #234). Tab stops stay in inches; only the scale changes.
public enum RulerUnit: String, Codable, CaseIterable, Sendable {
    case inches, centimeters, points, picas

    public var title: String { rawValue.capitalized }
    /// Size of one unit in points.
    public var points: Double {
        switch self {
        case .inches: 72
        case .centimeters: 72 / 2.54
        case .points: 1
        case .picas: 12
        }
    }
    /// Units between two labeled marks (best guess for points and picas: one inch).
    public var labelStep: Double {
        switch self {
        case .inches, .centimeters: 1
        case .points: 72
        case .picas: 6
        }
    }
    /// Ticks between two labeled marks.
    var ticksPerLabel: Int {
        switch self {
        case .inches, .points: 8
        case .centimeters: 10
        case .picas: 6
        }
    }
}

/// A tab stop: a position in inches from the ruler's 0, and its kind.
public struct TabStop: Hashable, Sendable {
    public var position: Double
    public var kind: TabStopKind

    public init(position: Double, kind: TabStopKind) {
        self.position = position
        self.kind = kind
    }
}

/// The ruler under the bars (docs/reference/mathtype6-mac-ui.md section 1, "Ruler"):
/// a strip of 5 tab-stop kind buttons, then a scale in inches at the equation zoom,
/// with the default tab stops (every 1/2 inch) as small inverted-T marks.
/// Click a kind button to select it; click the scale to add a stop of that kind;
/// click a stop to remove it.
@MainActor
public final class RulerView: NSView {
    public static let height: CGFloat = 34
    /// Height of the button strip (top part).
    static let stripHeight: CGFloat = 16
    static let buttonSize: CGFloat = 12
    static let buttonGap: CGFloat = 3
    /// x of the first kind button.
    static let buttonsX: CGFloat = 52
    /// Snap step for new stops, in inches.
    public static let snap: Double = 1.0 / 16
    /// A click this close (points) to a stop removes it.
    public static let hitTolerance: CGFloat = 3
    /// Default tab stops every 1/2 inch.
    public static let defaultStopInterval: Double = 0.5

    /// Equation zoom: 1 inch = 72 * zoom points.
    public var zoom: CGFloat = 2 { didSet { needsDisplay = true } }
    /// The scale's unit (Workspace Preferences, #234).
    public var units: RulerUnit = .inches { didSet { needsDisplay = true } }

    /// The labeled marks of the scale up to view x `maxX`: their x and their text.
    public func labelPositions(upTo maxX: CGFloat) -> [(x: CGFloat, label: String)] {
        let step = CGFloat(units.labelStep * units.points) * zoom
        var out: [(CGFloat, String)] = []
        var k = 0
        while originX + CGFloat(k) * step <= maxX {
            let v = Double(k) * units.labelStep
            out.append((originX + CGFloat(k) * step, v == v.rounded() ? String(Int(v)) : String(v)))
            k += 1
        }
        return out
    }
    /// x of the ruler's 0 (the equation margin).
    public var originX: CGFloat = 16 { didSet { needsDisplay = true } }

    public private(set) var selectedKind: TabStopKind = .left { didSet { needsDisplay = true } }
    public private(set) var tabStops: [TabStop] = [] { didSet { needsDisplay = true } }
    /// Called after the tab stops change.
    public var onChange: ((RulerView) -> Void)?

    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { false }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    public override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.ruler)
        setAccessibilityLabel("Ruler")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Geometry

    var pointsPerInch: CGFloat { 72 * zoom }

    /// The frame of a kind button (view coordinates, y down).
    public func buttonRect(_ kind: TabStopKind) -> NSRect {
        let i = CGFloat(TabStopKind.allCases.firstIndex(of: kind)!)
        let s = Self.buttonSize
        return NSRect(x: Self.buttonsX + i * (s + Self.buttonGap), y: (Self.stripHeight - s) / 2 + 1, width: s, height: s)
    }

    /// The scale area under the strip.
    var scaleRect: NSRect {
        NSRect(x: 0, y: Self.stripHeight, width: bounds.width, height: bounds.height - Self.stripHeight)
    }

    /// x in view coordinates of a position in inches.
    public func x(forInches inches: Double) -> CGFloat { originX + CGFloat(inches) * pointsPerInch }

    /// Position in inches of an x in view coordinates.
    public func inches(atX x: CGFloat) -> Double { Double((x - originX) / pointsPerInch) }

    // MARK: Model

    public func selectKind(_ kind: TabStopKind) { selectedKind = kind }

    /// Adds a stop of `kind` at `inches` (snapped to 1/16 inch). Replaces a stop at the same place.
    public func addStop(at inches: Double, kind: TabStopKind) {
        let p = (inches / Self.snap).rounded() * Self.snap
        guard p >= 0 else { return }
        var stops = tabStops.filter { abs($0.position - p) > 1e-9 }
        stops.append(TabStop(position: p, kind: kind))
        tabStops = stops.sorted { $0.position < $1.position }
        onChange?(self)
    }

    public func removeStop(_ stop: TabStop) {
        tabStops.removeAll { $0 == stop }
        onChange?(self)
    }

    /// A click: on a kind button selects it; on a stop removes it; elsewhere on the scale adds a stop.
    public func click(at point: CGPoint) {
        if let kind = TabStopKind.allCases.first(where: { buttonRect($0).insetBy(dx: -1, dy: -1).contains(point) }) {
            selectKind(kind)
            return
        }
        guard scaleRect.contains(point) else { return }
        if let hit = tabStops.min(by: { abs(x(forInches: $0.position) - point.x) < abs(x(forInches: $1.position) - point.x) }),
           abs(x(forInches: hit.position) - point.x) <= Self.hitTolerance {
            removeStop(hit)
            return
        }
        addStop(at: inches(atX: point.x), kind: selectedKind)
    }

    public override func mouseDown(with event: NSEvent) {
        click(at: convert(event.locationInWindow, from: nil))
    }

    // MARK: Drawing

    public override func draw(_ dirtyRect: NSRect) {
        PaletteMetrics.drawPinstripe(bounds)
        let ink = NSColor(white: 0.25, alpha: 1)
        for kind in TabStopKind.allCases { drawButton(kind) }

        // Scale: a white-ish band with ticks.
        let scale = scaleRect
        let top = scale.minY + 1, base = scale.maxY - 5
        NSColor(white: 0.55, alpha: 1).setFill()
        NSRect(x: 0, y: scale.minY, width: bounds.width, height: 1).fill()
        NSRect(x: 0, y: base, width: bounds.width, height: 1).fill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()

        ink.setFill()
        let n = units.ticksPerLabel
        let tick = CGFloat(units.labelStep * units.points) * zoom / CGFloat(n)
        var k = 0
        while true {
            let x = (originX + CGFloat(k) * tick).rounded(.down)
            if x > bounds.maxX { break }
            let len: CGFloat
            if k % n == 0 { len = base - top } else if n % 2 == 0, k % (n / 2) == 0 { len = 6 } else if k % 2 == 0 { len = 4 } else { len = 3 }
            NSRect(x: x, y: base - len, width: 1, height: len).fill()
            k += 1
        }
        for mark in labelPositions(upTo: bounds.maxX) {
            let label = NSAttributedString(string: mark.label, attributes: [
                .font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor.black,
            ])
            label.draw(at: NSPoint(x: mark.x.rounded(.down) + 2, y: top - 1))
        }

        // Default tab stops: small inverted-T marks on the bottom line, every 1/2 inch.
        NSColor(white: 0.35, alpha: 1).setFill()
        var d = Self.defaultStopInterval
        while x(forInches: d) <= bounds.maxX {
            let dx = x(forInches: d).rounded(.down)
            NSRect(x: dx, y: base, width: 1, height: 3).fill()
            NSRect(x: dx - 2, y: base + 3, width: 5, height: 1).fill()
            d += Self.defaultStopInterval
        }

        // User tab stops: the kind's mark, on the scale.
        for stop in tabStops {
            let sx = x(forInches: stop.position).rounded(.down)
            drawMark(stop.kind, in: NSRect(x: sx - 4, y: base - 10, width: 9, height: 10), color: .black)
        }
    }

    private func drawButton(_ kind: TabStopKind) {
        let r = buttonRect(kind)
        let sel = kind == selectedKind
        (sel ? NSColor(white: 0.40, alpha: 1) : NSColor.white).setFill()
        r.fill()
        NSColor(white: sel ? 0.25 : 0.50, alpha: 1).setStroke()
        NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
        drawMark(kind, in: r.insetBy(dx: 2, dy: 1.5), color: sel ? .white : .black)
    }

    /// The tab-stop glyph: an up arrow (the stop) with the kind's foot (y down).
    private func drawMark(_ kind: TabStopKind, in r: NSRect, color: NSColor) {
        color.setFill()
        color.setStroke()
        let cx = r.midX.rounded(.down) + 0.5
        let stem = NSBezierPath()
        stem.lineWidth = 1
        stem.move(to: NSPoint(x: cx, y: r.minY + 1))
        stem.line(to: NSPoint(x: cx, y: r.maxY))
        stem.stroke()
        let head = NSBezierPath()
        head.move(to: NSPoint(x: cx - 2.5, y: r.minY + 3.5))
        head.line(to: NSPoint(x: cx, y: r.minY))
        head.line(to: NSPoint(x: cx + 2.5, y: r.minY + 3.5))
        head.close()
        head.fill()
        let foot = r.maxY - 0.5
        func h(_ x0: CGFloat, _ x1: CGFloat) {
            let p = NSBezierPath(); p.lineWidth = 1
            p.move(to: NSPoint(x: x0, y: foot)); p.line(to: NSPoint(x: x1, y: foot)); p.stroke()
        }
        switch kind {
        case .left: h(cx, r.maxX)
        case .center: h(r.minX, r.maxX)
        case .right: h(r.minX, cx)
        case .relational:
            h(cx + 1.5, r.maxX)
            let p = NSBezierPath(); p.lineWidth = 1
            p.move(to: NSPoint(x: cx + 1.5, y: foot - 2.5)); p.line(to: NSPoint(x: r.maxX, y: foot - 2.5)); p.stroke()
        case .decimal:
            NSRect(x: cx + 2, y: foot - 2, width: 1.5, height: 1.5).fill()
        }
    }

    public override func accessibilityValue() -> Any? {
        tabStops.map { "\($0.kind.rawValue) \($0.position)" }.joined(separator: ", ")
    }
}
