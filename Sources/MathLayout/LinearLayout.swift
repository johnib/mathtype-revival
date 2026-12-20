import CoreText
import Foundation
import MathCore

/// One drawn character: a CoreText line at a pen position on the baseline.
public struct GlyphRun: @unchecked Sendable {
    public var line: CTLine
    public var font: CTFont
    public var style: Style
    /// Pen x of the glyph (after any space before it).
    public var x: Double
    public var advance: Double
    public var ascent: Double
    public var descent: Double
}

/// A laid-out row. Baseline at y = 0, y goes up.
public struct RowLayout: @unchecked Sendable {
    public var runs: [GlyphRun]
    /// Insertion point x for each gap 0 ... items.count.
    public var caretX: [Double]
    public var width: Double
    public var ascent: Double
    public var descent: Double
    /// Union of the glyph outlines (may stick out of the advance box, e.g. italic f).
    public var inkBounds: CGRect

    public var box: Box { Box(width: width, ascent: ascent, descent: descent) }

    /// The gap index nearest to `x`.
    public func hitTest(x: Double) -> Int {
        var best = 0
        for i in caretX.indices where abs(caretX[i] - x) < abs(caretX[best] - x) { best = i }
        return best
    }
}

/// Lays out one slot as a single row (M1: characters only).
public struct LinearLayout: Sendable {
    public var fonts: FontTable
    public var sizes: SizeTable
    public var spacing: Spacing

    public init(fonts: FontTable = .standard, sizes: SizeTable = SizeTable(), spacing: Spacing = .standard) {
        self.fonts = fonts
        self.sizes = sizes
        self.spacing = spacing
    }

    public func layout(_ slot: Slot) -> RowLayout {
        let resolved = slot.resolved()
        let full = sizes.fullPoints
        var runs: [GlyphRun] = []
        var caretX: [Double] = [0]
        var x = 0.0
        var ascent = 0.0, descent = 0.0
        var ink = CGRect.null

        for (i, item) in slot.items.enumerated() {
            let ch = item.char!
            let r = resolved[i]
            let points = sizes.points(ch.size ?? slot.size)
            let font = fonts.font(for: r.style, points: points)
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                // Fill with the context color, so the renderer can pick the color.
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            ]
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: String(Character(ch.scalar)), attributes: attrs))
            var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
            let advance = Double(CTLineGetTypographicBounds(line, &a, &d, &l))

            let (before, after) = space(around: i, resolved)
            x += before * full / 100
            runs.append(GlyphRun(line: line, font: font, style: r.style, x: x, advance: advance,
                                 ascent: Double(a), descent: Double(d)))
            let glyphInk = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            if !glyphInk.isEmpty { ink = ink.union(glyphInk.offsetBy(dx: x, dy: 0)) }
            x += advance + after * full / 100
            caretX.append(x)
            ascent = max(ascent, Double(a))
            descent = max(descent, Double(d))
        }

        if slot.items.isEmpty {
            // An empty slot is as tall as a Variable letter at the slot size.
            let font = fonts.font(for: .variable, points: sizes.points(slot.size))
            ascent = Double(CTFontGetAscent(font))
            descent = Double(CTFontGetDescent(font))
        }
        return RowLayout(runs: runs, caretX: caretX, width: x, ascent: ascent, descent: descent,
                         inkBounds: ink.isNull ? .zero : ink)
    }

    /// Space before and after item i, in percent of full size.
    private func space(around i: Int, _ r: [ResolvedChar]) -> (Double, Double) {
        switch r[i].mathClass {
        case .binary: return (spacing.binary, spacing.binary)
        case .relation: return (i == 0 ? 0 : spacing.relation, i == r.count - 1 ? 0 : spacing.relation)
        case .punctuation: return (0, i == r.count - 1 ? 0 : spacing.punctuation)
        default:
            // sin x: space after the name when an operand follows.
            if r[i].endsFunction, i + 1 < r.count,
               r[i + 1].mathClass == .ordinary || r[i + 1].mathClass == .open {
                return (0, spacing.functionArgument)
            }
            return (0, 0)
        }
    }
}
