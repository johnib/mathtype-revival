// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import CoreText

/// A small picture of a palette item, drawn in code (no artwork files).
/// A tiny box layout: text, empty slots (dotted boxes) and template shapes.
public indirect enum PaletteIcon: Hashable, Sendable {
    /// Upright text (Times for Latin letters and digits, STIX Two Math for symbols).
    case text(String)
    /// Italic text (variables).
    case italic(String)
    /// An empty slot: a small dotted box.
    case slot
    /// Items side by side.
    case row([PaletteIcon])
    /// A horizontal gap, in units of the icon size.
    case gap(Double)
    /// The content at a smaller size (factor of the current size).
    case scaled(PaletteIcon, Double)
    /// Numerator over denominator. `reduced` draws both at script size.
    case fraction(PaletteIcon, PaletteIcon, reduced: Bool)
    /// Diagonal fraction: numerator up-left, denominator down-right.
    case diagonal(PaletteIcon, PaletteIcon, reduced: Bool)
    /// Superscript and/or subscript after (or before, `pre`) the base.
    case scripts(PaletteIcon, sup: PaletteIcon?, sub: PaletteIcon?, pre: Bool)
    /// Limits stacked over and/or under the base.
    case limits(PaletteIcon, over: PaletteIcon?, under: PaletteIcon?)
    /// A radical sign with an optional index.
    case radical(index: PaletteIcon?, PaletteIcon)
    /// Long division sign, with an optional quotient slot on top.
    case longDivision(quotient: Bool)
    /// Fence characters around the body; "" = no fence on that side.
    case fence(String, String, PaletteIcon)
    /// A mark drawn over (or under) the body; `stretch` widens it to the body.
    case accent(PaletteIcon, String, below: Bool, stretch: Bool)
    /// Lines over, under or through the body.
    case lines(PaletteIcon, LineKind)
    /// A rows x columns grid of slots.
    case grid(rows: Int, columns: Int)
    /// A box with some edges drawn.
    case box(PaletteIcon, Edges)
    /// Two slots with a space of `em` between them, marked under the gap.
    case space(Double)
    /// A matrix of entries: rows of icons, columns aligned and centered,
    /// rows evenly spaced and centered on the math axis.
    case matrix([[PaletteIcon]])

    public enum LineKind: Hashable, Sendable {
        case over, overDouble, under, underDouble, strikeHorizontal, strikeX, strikeUp, strikeDown
    }

    public struct Edges: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let top = Edges(rawValue: 1)
        public static let bottom = Edges(rawValue: 2)
        public static let left = Edges(rawValue: 4)
        public static let right = Edges(rawValue: 8)
        public static let all: Edges = [.top, .bottom, .left, .right]
    }
}

public extension PaletteIcon {
    /// Shorthand for a row from a mix of text and slots: "▫" becomes a slot.
    static func t(_ s: String) -> PaletteIcon {
        var parts: [PaletteIcon] = []
        var buf = ""
        for ch in s {
            if ch == "▫" {
                if !buf.isEmpty { parts.append(.text(buf)); buf = "" }
                parts.append(.slot)
            } else { buf.append(ch) }
        }
        if !buf.isEmpty { parts.append(.text(buf)) }
        return parts.count == 1 ? parts[0] : .row(parts)
    }
}

/// Lays out and draws `PaletteIcon`s with CoreText and CoreGraphics.
@MainActor
public enum PaletteIconRenderer {
    struct Box {
        var w: CGFloat
        var a: CGFloat // above baseline
        var d: CGFloat // below baseline
        var draw: (CGContext, CGPoint) -> Void
    }

    static let textFontName = "TimesNewRomanPSMT"
    static let italicFontName = "TimesNewRomanPS-ItalicMT"
    static let symbolFontName = "STIXTwoMath-Regular"
    static let ink = CGColor(gray: 0, alpha: 1)
    static let slotInk = CGColor(gray: 0.1, alpha: 1)

    static func font(for s: String, italic: Bool, size: CGFloat) -> CTFont {
        let latin = s.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == " " || $0 == "!" || $0 == "," || $0 == ".") }
        let name = italic ? italicFontName : (latin ? textFontName : symbolFontName)
        return CTFontCreateWithName(name as CFString, size, nil)
    }

    static func layout(_ icon: PaletteIcon, size s: CGFloat) -> Box {
        switch icon {
        case .text(let str): return text(str, italic: false, size: s)
        case .italic(let str): return text(str, italic: true, size: s)
        case .slot:
            let w = s * 0.5, h = s * 0.62
            return Box(w: w, a: h * 0.9, d: h * 0.1) { ctx, o in
                ctx.saveGState()
                ctx.setStrokeColor(slotInk)
                ctx.setLineWidth(max(0.6, s * 0.06))
                ctx.setLineDash(phase: 0, lengths: [max(0.8, s * 0.07), max(0.8, s * 0.07)])
                ctx.stroke(CGRect(x: o.x + 0.5, y: o.y - h * 0.1, width: w - 1, height: h))
                ctx.restoreGState()
            }
        case .gap(let em):
            return Box(w: s * em, a: 0, d: 0) { _, _ in }
        case .row(let items):
            let boxes = items.map { layout($0, size: s) }
            let pad = s * 0.06
            let w = boxes.reduce(0) { $0 + $1.w } + pad * CGFloat(max(0, boxes.count - 1))
            return Box(w: w, a: boxes.map(\.a).max() ?? 0, d: boxes.map(\.d).max() ?? 0) { ctx, o in
                var x = o.x
                for b in boxes { b.draw(ctx, CGPoint(x: x, y: o.y)); x += b.w + pad }
            }
        case .scaled(let inner, let f):
            return layout(inner, size: s * f)
        case .fraction(let n, let dn, let reduced):
            let cs = reduced ? s * 0.6 : s * 0.8
            let nb = layout(n, size: cs), db = layout(dn, size: cs)
            let axis = s * 0.25, gap = s * 0.1, over = s * 0.08
            let w = max(nb.w, db.w) + 2 * over
            let a = axis + gap + nb.d + nb.a
            let d = max(0, -(axis - gap - db.a - db.d))
            return Box(w: w, a: a, d: d) { ctx, o in
                nb.draw(ctx, CGPoint(x: o.x + (w - nb.w) / 2, y: o.y + axis + gap + nb.d))
                db.draw(ctx, CGPoint(x: o.x + (w - db.w) / 2, y: o.y + axis - gap - db.a))
                ctx.setFillColor(ink)
                ctx.fill(CGRect(x: o.x, y: o.y + axis - s * 0.03, width: w, height: max(0.6, s * 0.06)))
            }
        case .diagonal(let n, let dn, let reduced):
            let cs = reduced ? s * 0.6 : s * 0.75
            let nb = layout(n, size: cs), db = layout(dn, size: cs)
            let w = nb.w + db.w + s * 0.3
            let top = s * 0.25 + nb.d + nb.a + s * 0.05
            let bottom = db.a - s * 0.2 + db.d
            return Box(w: w, a: top, d: max(0, bottom)) { ctx, o in
                nb.draw(ctx, CGPoint(x: o.x, y: o.y + s * 0.3 + nb.d))
                db.draw(ctx, CGPoint(x: o.x + nb.w + s * 0.3, y: o.y + s * 0.2 - db.a))
                ctx.setStrokeColor(ink)
                ctx.setLineWidth(max(0.6, s * 0.06))
                ctx.move(to: CGPoint(x: o.x + nb.w + s * 0.02, y: o.y - bottom))
                ctx.addLine(to: CGPoint(x: o.x + nb.w + s * 0.28, y: o.y + top))
                ctx.strokePath()
            }
        case .scripts(let base, let sup, let sub, let pre):
            let bb = layout(base, size: s)
            let sp = sup.map { layout($0, size: s * 0.6) }
            let sb = sub.map { layout($0, size: s * 0.6) }
            let sw = max(sp?.w ?? 0, sb?.w ?? 0)
            let supY = bb.a * 0.55, subY = -bb.d - s * 0.12
            let a = max(bb.a, supY + (sp.map { $0.a + $0.d } ?? 0))
            let d = max(bb.d, sb.map { -subY + $0.a * 0.4 + $0.d } ?? 0)
            let gap = s * 0.04
            return Box(w: bb.w + sw + gap, a: a, d: d) { ctx, o in
                let bx = pre ? o.x + sw + gap : o.x
                let sx = pre ? o.x : o.x + bb.w + gap
                bb.draw(ctx, CGPoint(x: bx, y: o.y))
                if let sp { sp.draw(ctx, CGPoint(x: sx + (pre ? sw - sp.w : 0), y: o.y + supY + sp.d)) }
                if let sb { sb.draw(ctx, CGPoint(x: sx + (pre ? sw - sb.w : 0), y: o.y + subY)) }
            }
        case .limits(let base, let over, let under):
            let bb = layout(base, size: s)
            let ob = over.map { layout($0, size: s * 0.6) }
            let ub = under.map { layout($0, size: s * 0.6) }
            let gap = s * 0.08
            let w = max(bb.w, ob?.w ?? 0, ub?.w ?? 0)
            let a = bb.a + (ob.map { gap + $0.d + $0.a } ?? 0)
            let d = bb.d + (ub.map { gap + $0.a + $0.d } ?? 0)
            return Box(w: w, a: a, d: d) { ctx, o in
                bb.draw(ctx, CGPoint(x: o.x + (w - bb.w) / 2, y: o.y))
                if let ob { ob.draw(ctx, CGPoint(x: o.x + (w - ob.w) / 2, y: o.y + bb.a + gap + ob.d)) }
                if let ub { ub.draw(ctx, CGPoint(x: o.x + (w - ub.w) / 2, y: o.y - bb.d - gap - ub.a)) }
            }
        case .radical(let index, let body):
            let bb = layout(body, size: s)
            let ib = index.map { layout($0, size: s * 0.5) }
            let sign = s * 0.5, gap = s * 0.08
            let lead = max(0, (ib?.w ?? 0) - sign * 0.4)
            let top = bb.a + gap
            return Box(w: lead + sign + bb.w + gap, a: top + s * 0.06, d: bb.d) { ctx, o in
                let x0 = o.x + lead
                ctx.setStrokeColor(ink)
                ctx.setLineWidth(max(0.6, s * 0.06))
                ctx.move(to: CGPoint(x: x0, y: o.y + (top - bb.d) * 0.45))
                ctx.addLine(to: CGPoint(x: x0 + sign * 0.25, y: o.y + (top - bb.d) * 0.5))
                ctx.addLine(to: CGPoint(x: x0 + sign * 0.55, y: o.y - bb.d))
                ctx.addLine(to: CGPoint(x: x0 + sign, y: o.y + top))
                ctx.addLine(to: CGPoint(x: x0 + sign + bb.w + gap, y: o.y + top))
                ctx.strokePath()
                bb.draw(ctx, CGPoint(x: x0 + sign + gap * 0.5, y: o.y))
                if let ib { ib.draw(ctx, CGPoint(x: o.x, y: o.y + (top - bb.d) * 0.6)) }
            }
        case .longDivision(let quotient):
            let bb = layout(.slot, size: s)
            let qb = layout(.slot, size: s)
            let lead = s * 0.3, gap = s * 0.1
            let top = bb.a + gap
            let a = top + (quotient ? gap + qb.d + qb.a : s * 0.04)
            return Box(w: lead + bb.w + gap * 2, a: a, d: bb.d + s * 0.05) { ctx, o in
                ctx.setStrokeColor(ink)
                ctx.setLineWidth(max(0.6, s * 0.06))
                ctx.move(to: CGPoint(x: o.x + lead + bb.w + gap * 2, y: o.y + top))
                ctx.addLine(to: CGPoint(x: o.x + lead * 0.4, y: o.y + top))
                ctx.addQuadCurve(to: CGPoint(x: o.x + lead * 0.4, y: o.y - bb.d - s * 0.05),
                                 control: CGPoint(x: o.x + lead * 1.1, y: o.y + (top - bb.d) / 2))
                ctx.strokePath()
                bb.draw(ctx, CGPoint(x: o.x + lead + gap, y: o.y))
                if quotient { qb.draw(ctx, CGPoint(x: o.x + lead + gap, y: o.y + top + gap + qb.d)) }
            }
        case .fence(let l, let r, let body):
            let bb = layout(body, size: s)
            let h = bb.a + bb.d + s * 0.12
            let lb = fenceGlyph(l, height: h, size: s)
            let rb = fenceGlyph(r, height: h, size: s)
            let gap = s * 0.04
            return Box(w: lb.w + bb.w + rb.w + 2 * gap, a: bb.a + s * 0.06, d: bb.d + s * 0.06) { ctx, o in
                let bottom = o.y - bb.d - s * 0.06
                lb.draw(ctx, CGPoint(x: o.x, y: bottom))
                bb.draw(ctx, CGPoint(x: o.x + lb.w + gap, y: o.y))
                rb.draw(ctx, CGPoint(x: o.x + lb.w + bb.w + 2 * gap, y: bottom))
            }
        case .accent(let body, let mark, let below, let stretch):
            let bb = layout(body, size: s)
            let mb = text(mark, italic: false, size: s * 0.75)
            let mh = mb.a + mb.d
            let gap = s * 0.04
            let w = max(bb.w, stretch ? bb.w : mb.w)
            let a = below ? bb.a : bb.a + gap + mh
            let d = below ? bb.d + gap + mh : bb.d
            return Box(w: w, a: a, d: d) { ctx, o in
                bb.draw(ctx, CGPoint(x: o.x + (w - bb.w) / 2, y: o.y))
                let y = below ? o.y - bb.d - gap - mb.a : o.y + bb.a + gap + mb.d
                ctx.saveGState()
                if stretch && mb.w > 0 {
                    let fx = w / mb.w
                    ctx.translateBy(x: o.x, y: y)
                    ctx.scaleBy(x: fx, y: 1)
                    mb.draw(ctx, .zero)
                } else {
                    mb.draw(ctx, CGPoint(x: o.x + (w - mb.w) / 2, y: y))
                }
                ctx.restoreGState()
            }
        case .lines(let body, let kind):
            let bb = layout(body, size: s)
            let gap = s * 0.1, lw = max(0.6, s * 0.06)
            var a = bb.a, d = bb.d
            switch kind {
            case .over: a += gap + lw
            case .overDouble: a += gap * 2 + lw * 2
            case .under: d += gap + lw
            case .underDouble: d += gap * 2 + lw * 2
            default: break
            }
            return Box(w: bb.w, a: a, d: d) { ctx, o in
                bb.draw(ctx, o)
                ctx.setStrokeColor(ink)
                ctx.setFillColor(ink)
                ctx.setLineWidth(lw)
                let x0 = o.x, x1 = o.x + bb.w
                func hline(_ y: CGFloat) { ctx.fill(CGRect(x: x0, y: y, width: bb.w, height: lw)) }
                switch kind {
                case .over: hline(o.y + bb.a + gap)
                case .overDouble: hline(o.y + bb.a + gap); hline(o.y + bb.a + gap * 2 + lw)
                case .under: hline(o.y - bb.d - gap - lw)
                case .underDouble: hline(o.y - bb.d - gap - lw); hline(o.y - bb.d - gap * 2 - lw * 2)
                case .strikeHorizontal: hline(o.y + (bb.a - bb.d) / 2)
                case .strikeX:
                    ctx.move(to: CGPoint(x: x0, y: o.y - bb.d)); ctx.addLine(to: CGPoint(x: x1, y: o.y + bb.a))
                    ctx.move(to: CGPoint(x: x0, y: o.y + bb.a)); ctx.addLine(to: CGPoint(x: x1, y: o.y - bb.d))
                    ctx.strokePath()
                case .strikeUp:
                    ctx.move(to: CGPoint(x: x0, y: o.y - bb.d)); ctx.addLine(to: CGPoint(x: x1, y: o.y + bb.a))
                    ctx.strokePath()
                case .strikeDown:
                    ctx.move(to: CGPoint(x: x0, y: o.y + bb.a)); ctx.addLine(to: CGPoint(x: x1, y: o.y - bb.d))
                    ctx.strokePath()
                }
            }
        case .grid(let rows, let columns):
            let cell = layout(.slot, size: s * 0.8)
            let gx = s * 0.12, gy = s * 0.08
            let w = CGFloat(columns) * cell.w + CGFloat(columns - 1) * gx
            let h = CGFloat(rows) * (cell.a + cell.d) + CGFloat(rows - 1) * gy
            let axis = s * 0.25
            return Box(w: w, a: axis + h / 2, d: max(0, h / 2 - axis)) { ctx, o in
                let top = o.y + axis + h / 2
                for r in 0..<rows {
                    for c in 0..<columns {
                        let x = o.x + CGFloat(c) * (cell.w + gx)
                        let y = top - CGFloat(r) * (cell.a + cell.d + gy) - cell.a
                        cell.draw(ctx, CGPoint(x: x, y: y))
                    }
                }
            }
        case .box(let body, let edges):
            let bb = layout(body, size: s)
            let p = s * 0.1, lw = max(0.6, s * 0.06)
            return Box(w: bb.w + 2 * p, a: bb.a + p, d: bb.d + p) { ctx, o in
                bb.draw(ctx, CGPoint(x: o.x + p, y: o.y))
                ctx.setFillColor(ink)
                let r = CGRect(x: o.x, y: o.y - bb.d - p, width: bb.w + 2 * p, height: bb.a + bb.d + 2 * p)
                if edges.contains(.top) { ctx.fill(CGRect(x: r.minX, y: r.maxY - lw, width: r.width, height: lw)) }
                if edges.contains(.bottom) { ctx.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: lw)) }
                if edges.contains(.left) { ctx.fill(CGRect(x: r.minX, y: r.minY, width: lw, height: r.height)) }
                if edges.contains(.right) { ctx.fill(CGRect(x: r.maxX - lw, y: r.minY, width: lw, height: r.height)) }
            }
        case .space(let em):
            let a = layout(.italic("a"), size: s), b = layout(.italic("b"), size: s)
            let g = max(s * 0.08, s * em)
            return Box(w: a.w + g + b.w, a: max(a.a, b.a), d: max(a.d, b.d) + s * 0.15) { ctx, o in
                a.draw(ctx, o)
                b.draw(ctx, CGPoint(x: o.x + a.w + g, y: o.y))
                ctx.setFillColor(CGColor(gray: 0.45, alpha: 1))
                let y = o.y - s * 0.15
                ctx.fill(CGRect(x: o.x + a.w, y: y, width: max(0.6, g), height: max(0.6, s * 0.05)))
            }
        case .matrix(let rows):
            let es = s * 0.8
            let boxes = rows.map { $0.map { layout($0, size: es) } }
            let columns = boxes.map(\.count).max() ?? 0
            guard columns > 0 else { return Box(w: 0, a: 0, d: 0) { _, _ in } }
            var colW = [CGFloat](repeating: 0, count: columns)
            for r in boxes { for (c, b) in r.enumerated() { colW[c] = max(colW[c], b.w) } }
            let rowA = boxes.map { $0.map(\.a).max() ?? 0 }
            let rowD = boxes.map { $0.map(\.d).max() ?? 0 }
            let gx = s * 0.35, gy = s * 0.18
            let w = colW.reduce(0, +) + gx * CGFloat(columns - 1)
            let h = zip(rowA, rowD).reduce(0) { $0 + $1.0 + $1.1 } + gy * CGFloat(max(0, rows.count - 1))
            let axis = s * 0.25
            return Box(w: w, a: axis + h / 2, d: max(0, h / 2 - axis)) { ctx, o in
                var top = o.y + axis + h / 2
                for (ri, r) in boxes.enumerated() {
                    let baseline = top - rowA[ri]
                    var x = o.x
                    for (c, b) in r.enumerated() {
                        b.draw(ctx, CGPoint(x: x + (colW[c] - b.w) / 2, y: baseline))
                        x += colW[c] + gx
                    }
                    top = baseline - rowD[ri] - gy
                }
            }
        }
    }

    static func text(_ str: String, italic: Bool, size: CGFloat) -> Box {
        let font = font(for: str, italic: italic, size: size)
        let attr = NSAttributedString(string: str, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ])
        let line = CTLineCreateWithAttributedString(attr)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let a = max(ink.maxY, size * 0.45)
        let d = max(-ink.minY, 0)
        return Box(w: width, a: a, d: d) { ctx, o in
            ctx.saveGState()
            ctx.setFillColor(Self.ink)
            ctx.textMatrix = .identity
            ctx.textPosition = o
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
    }

    /// A fence character stretched to `height`. Its origin is the bottom of the fence.
    static func fenceGlyph(_ str: String, height: CGFloat, size: CGFloat) -> Box {
        guard !str.isEmpty else { return Box(w: 0, a: 0, d: 0) { _, _ in } }
        let t = text(str, italic: false, size: size)
        let font = font(for: str, italic: false, size: size)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: str, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let fy = ink.height > 0 ? height / ink.height : 1
        return Box(w: t.w, a: height, d: 0) { ctx, o in
            ctx.saveGState()
            ctx.setFillColor(Self.ink)
            ctx.translateBy(x: o.x, y: o.y)
            ctx.scaleBy(x: 1, y: fy)
            ctx.textMatrix = .identity
            ctx.textPosition = CGPoint(x: 0, y: -ink.minY)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
    }

    /// Natural size of the icon at `pointSize`.
    public static func naturalSize(_ icon: PaletteIcon, pointSize: CGFloat) -> CGSize {
        let b = layout(icon, size: pointSize)
        return CGSize(width: b.w, height: b.a + b.d)
    }

    /// Draws the icon centered in `rect` (y up), shrunk to fit if needed.
    public static func draw(_ icon: PaletteIcon, in rect: CGRect, pointSize: CGFloat, ctx: CGContext) {
        let b = layout(icon, size: pointSize)
        let h = b.a + b.d
        guard b.w > 0, h > 0 else { return }
        let f = min(1, rect.width / b.w, rect.height / h)
        ctx.saveGState()
        ctx.translateBy(x: rect.midX - b.w * f / 2, y: rect.midY - h * f / 2 + b.d * f)
        ctx.scaleBy(x: f, y: f)
        b.draw(ctx, .zero)
        ctx.restoreGState()
    }

    /// The icon as an image of `size` points (for tests and for menus).
    public static func image(_ icon: PaletteIcon, size: CGSize, pointSize: CGFloat) -> NSImage {
        NSImage(size: size, flipped: false) { r in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            draw(icon, in: r.insetBy(dx: 1, dy: 1), pointSize: pointSize, ctx: ctx)
            return true
        }
    }
}
