// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Foundation
import MathCore

/// One drawn character, or a line of right-to-left text (#512): a CoreText line at a pen position on a baseline.
public struct GlyphRun: @unchecked Sendable {
    public var line: CTLine
    public var font: CTFont
    public var style: Style
    /// Pen x of the glyph (after any space before it).
    public var x: Double
    /// Baseline y of the glyph (0 for the root slot, y up).
    public var y: Double = 0
    public var advance: Double
    public var ascent: Double
    public var descent: Double
    /// Format > Color (#164). Nil: the drawing color (black).
    public var color: EquationColor?
    /// A MathType space (zero, 1-pt, thin, thick, em): View > Show All marks it (#220).
    public var isExplicitSpace = false
    /// Right-to-left text whose letters do not all look the same (color, nudge): the letters of
    /// `line` that this run draws, as UTF-16 offsets. Nil: all of them.
    var letters: Set<Int>?
}

/// A filled rectangle: fraction bars and radical overbars.
public struct Rule: Equatable, Sendable {
    public var rect: CGRect
    /// Format > Color (#164). Nil: the drawing color (black).
    public var color: EquationColor?
}

/// A stretchy glyph from the MATH table (fence, radical), drawn at `origin`.
public struct StretchedGlyph: @unchecked Sendable {
    public var font: MathFont
    public var construction: GlyphConstruction
    /// Glyph origin (baseline-left), y up.
    public var origin: CGPoint
    /// Ink bounds at `origin`.
    public var bounds: CGRect
    /// Format > Color (#164). Nil: the drawing color (black).
    public var color: EquationColor?
}

/// A straight stroke: the bar of a diagonal fraction.
public struct Stroke: Equatable, Sendable {
    public var from: CGPoint
    public var to: CGPoint
    public var width: Double
    /// Format > Color (#164). Nil: the drawing color (black).
    public var color: EquationColor?
}

/// Where a slot sits in the layout. All values in layout points, y up.
public struct SlotFrame: Equatable, Sendable {
    public var path: SlotPath
    public var size: SizeRole
    /// Baseline-left point of the slot.
    public var origin: CGPoint
    public var width: Double
    public var ascent: Double
    public var descent: Double
    /// Insertion point x (absolute) for each gap 0 ... items.count.
    public var caretX: [Double]
    /// The dotted box of an empty slot (absolute), or nil if the slot has items.
    public var emptyBox: CGRect?
    /// The items that are lines, a pile. A click at them goes into one of the lines, not beside them (#561, #593).
    var piles: [Int] = []
    /// The lines of right-to-left text (#512): their items, and from x to x (absolute) of each one.
    var lines: [Range<Int>: [ClosedRange<Double>]] = [:]

    public var rect: CGRect {
        CGRect(x: origin.x, y: origin.y - descent, width: width, height: ascent + descent)
    }

    /// The pile at `x`. One that is first or last in the slot also has all the space at that side of it.
    func pile(at x: Double) -> Int? {
        piles.first { ($0 == 0 || caretX[$0] <= x) && ($0 == caretX.count - 2 || x <= caretX[$0 + 1]) }
    }

    /// Where the items `items` are, from x to x (absolute), from left to right: one piece, or more when
    /// they start or end inside right-to-left text (#512).
    public func pieces(of items: Range<Int>) -> [ClosedRange<Double>] {
        guard !items.isEmpty, caretX.indices.contains(items.lowerBound), caretX.indices.contains(items.upperBound) else { return [] }
        var parts: [ClosedRange<Double>] = []
        func add(_ r: Range<Int>) {
            let a = caretX[r.lowerBound], b = caretX[r.upperBound]
            if !r.isEmpty { parts.append(min(a, b)...max(a, b)) }
        }
        // A line that is not selected as a whole goes letter by letter.
        var from = items.lowerBound
        for (line, spans) in lines.sorted(by: { $0.key.lowerBound < $1.key.lowerBound }) {
            let part = line.clamped(to: items)
            if part.isEmpty || part == line { continue }
            add(from..<part.lowerBound)
            parts += part.map { spans[$0 - line.lowerBound] }.filter { $0.lowerBound < $0.upperBound }
            from = part.upperBound
        }
        add(from..<items.upperBound)
        parts.sort { $0.lowerBound < $1.lowerBound }
        return parts.reduce(into: []) { out, p in
            if let last = out.last, p.lowerBound <= last.upperBound + 1e-6 {
                out[out.count - 1] = last.lowerBound...max(last.upperBound, p.upperBound)
            } else {
                out.append(p)
            }
        }
    }
}

/// A laid-out equation (or one slot as the root). Baseline at y = 0, y goes up.
public struct RowLayout: @unchecked Sendable {
    public var runs: [GlyphRun]
    /// Insertion point x for each gap of the root slot.
    public var caretX: [Double]
    public var width: Double
    public var ascent: Double
    public var descent: Double
    /// Union of everything drawn (glyph outlines, rules, stretchy glyphs, empty
    /// slot boxes). May stick out of the advance box, e.g. italic f.
    public var inkBounds: CGRect
    public var rules: [Rule] = []
    public var glyphs: [StretchedGlyph] = []
    public var strokes: [Stroke] = []
    /// Every slot, in depth-first (Tab) order; the root is first.
    public var slots: [SlotFrame] = []

    public var box: Box { Box(width: width, ascent: ascent, descent: descent) }

    public func frame(for path: SlotPath) -> SlotFrame? { slots.first { $0.path == path } }

    /// The gap index of the root slot nearest to `x`.
    public func hitTest(x: Double) -> Int { Self.nearest(caretX, x) }

    /// The insertion point for a point in layout coordinates: the smallest slot
    /// that contains the point (else the nearest slot), and its nearest gap. At lines it is in the
    /// line nearest to the height of the point; the gap beside them is only for a point at the item next to them.
    public func hitTest(_ p: CGPoint) -> Cursor {
        let containing = slots.filter { $0.rect.insetBy(dx: -0.5, dy: -0.5).contains(p) }
        let frame = containing.min { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
            ?? slots.min { Self.distance(p, $0.rect) < Self.distance(p, $1.rect) }
        guard var frame else { return Cursor(index: 0) }
        while let pile = frame.pile(at: Double(p.x)),
              let line = slots.filter({ $0.path.parent?.path == frame.path && $0.path.parent?.item == pile })
                .min(by: { Self.height(p, $0.rect) < Self.height(p, $1.rect) }) {
            frame = line
        }
        return Cursor(path: frame.path, index: Self.nearest(frame.caretX, Double(p.x)))
    }

    /// Index of the value in `xs` nearest to `x` (the first on a tie).
    public static func nearest(_ xs: [Double], _ x: Double) -> Int {
        var best = 0
        for i in xs.indices where abs(xs[i] - x) < abs(xs[best] - x) { best = i }
        return best
    }

    /// How far `p` is above or below `r`.
    private static func height(_ p: CGPoint, _ r: CGRect) -> CGFloat { max(r.minY - p.y, 0, p.y - r.maxY) }

    private static func distance(_ p: CGPoint, _ r: CGRect) -> Double {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return Double(dx * dx + dy * dy)
    }
}

/// Lays out an equation: characters with auto styles and spacing, and the M2
/// templates with the STIX Two Math MATH constants at the slot's size.
public struct LinearLayout: Sendable {
    public var fonts: FontTable
    public var sizes: SizeTable
    public var spacing: Spacing
    /// Preferences > Functions Recognized (#222), longest first.
    public var functionNames: [String] = AutoStyle.functionNames

    public init(fonts: FontTable = .standard, sizes: SizeTable = SizeTable(), spacing: Spacing = .standard,
                functionNames: [String] = AutoStyle.functionNames) {
        self.fonts = fonts
        self.sizes = sizes
        self.spacing = spacing
        self.functionNames = functionNames
    }

    public func layout(_ equation: Equation) -> RowLayout { layout(equation.root) }

    public func layout(_ slot: Slot) -> RowLayout {
        let p = AutoStyle.$recognized.withValue(functionNames) { layoutSlot(slot, path: .root) }
        return RowLayout(runs: p.runs, caretX: p.slots[0].caretX, width: p.width, ascent: p.ascent,
                         descent: p.descent, inkBounds: p.ink.isNull ? .zero : p.ink, rules: p.rules,
                         glyphs: p.glyphs, strokes: p.strokes, slots: p.slots)
    }

    /// The MATH-table font at the size of a role. Constants come from it.
    public func mathFont(_ role: SizeRole) -> MathFont { MathFontCache.font(size: sizes.points(role)) }

    /// The MATH constants at the size of a role, scaled by the Define Spacing rows (#157).
    public func constants(_ role: SizeRole) -> MathConstants {
        var c = mathFont(role).constants
        let k = spacing.scale
        c.superscriptShiftUp *= k(.superscriptHeight)
        c.subscriptShiftDown *= k(.subscriptDepth)
        c.subSuperscriptGapMin *= k(.subSupGap)
        c.upperLimitGapMin *= k(.limitHeight)
        c.upperLimitBaselineRiseMin *= k(.limitHeight)
        c.lowerLimitGapMin *= k(.limitDepth)
        c.lowerLimitBaselineDropMin *= k(.limitDepth)
        c.fractionNumeratorShiftUp *= k(.numeratorHeight)
        c.fractionNumeratorDisplayStyleShiftUp *= k(.numeratorHeight)
        c.fractionDenominatorShiftDown *= k(.denominatorDepth)
        c.fractionDenominatorDisplayStyleShiftDown *= k(.denominatorDepth)
        c.fractionRuleThickness *= k(role == .sub || role == .subSub ? .subfractionBarThickness : .fractionBarThickness)
        c.fractionNumeratorGapMin *= k(.fractionGap)
        c.fractionNumDisplayStyleGapMin *= k(.fractionGap)
        c.fractionDenominatorGapMin *= k(.fractionGap)
        c.fractionDenomDisplayStyleGapMin *= k(.fractionGap)
        c.radicalVerticalGap *= k(.radicalGapVertical)
        c.radicalDisplayStyleVerticalGap *= k(.radicalGapVertical)
        c.radicalRuleThickness *= k(.radicalStrokeThickness)
        return c
    }

    // MARK: Slots

    /// For a test: counts the slots that a layout works on (#510).
    final class Counter: @unchecked Sendable { var slots = 0 }
    @TaskLocal static var counter: Counter?

    private func layoutSlot(_ original: Slot, path: SlotPath) -> Piece {
        Self.counter?.slots += 1
        // A prime that is a character of its own is laid out as a mark on its letter (#602).
        let withPrimes = original.withPrimesOnLetters(), slot = withPrimes?.slot ?? original
        /// The item of `original` that is item `i` of `slot`.
        func place(_ i: Int) -> Int { withPrimes?.first[i] ?? i }
        var primesAt: [Int: ClosedRange<Double>] = [:]
        let resolved = slot.resolved()
        let full = sizes.fullPoints
        let points = sizes.points(slot.size)
        var piece = Piece()
        var caretX: [Double] = [0]
        var x = 0.0
        var children = Piece()
        var itemInk: [CGRect] = []
        // The item before, with no nudge, and its place. Nil: right-to-left text.
        var previous: (piece: Piece, x: Double)?
        let inkGap = spacing.inkGap * points / 100
        /// More space before `next`, when its bar or arrow would run into that of the item before (#571, #586).
        func spaceBetweenLines(_ next: Piece, at x: Double) -> Double {
            guard let left = previous else { return 0 }
            return [(left.piece.overLine, next.overLine), (left.piece.underLine, next.underLine)].reduce(0) { out, lines in
                guard let a = lines.0, let b = lines.1 else { return out }
                return max(out, left.x + a.upperBound + inkGap - x - b.lowerBound)
            }
        }
        // The slots of the next item, when a left script needed them before that item's turn.
        var nextSlots: [Piece]?

        let functionSpace = functionSpaces(slot, resolved)
        // Right-to-left text is laid out as a line, all its items at once (#512).
        let lines = Dictionary(uniqueKeysWithValues: RightToLeft.lines(in: slot, resolved).map {
            ($0.lowerBound, (items: $0, text: textLine(slot, $0, resolved)))
        })
        var spans: [Range<Int>: [ClosedRange<Double>]] = [:]
        for (i, item) in slot.items.enumerated() {
            if i < itemInk.count { continue } // in the line before
            if let (items, line) = lines[i] {
                var text = line
                x += (space(around: i, resolved, in: slot.size).0 + functionSpace[i].before) * full / 100
                if i > 0, !text.piece.ink.isNull, text.piece.ink.minX < 0, resolved[i].style == .variable,
                   Self.isFenceOrBar(slot.items[i - 1], resolved[i - 1]) {
                    x -= Double(text.piece.ink.minX)
                }
                text.piece.translate(dx: x, dy: 0)
                piece.merge(text.piece)
                let last = items.upperBound - 1
                itemInk += items.map { _ in text.rightInk.offsetBy(dx: x, dy: 0) } // what a script after the text touches
                spans[items] = text.spans.map { $0.lowerBound + x...$0.upperBound + x }
                // The gap before a vowel point of the first letter is where the one before the letter is.
                caretX += text.caretX.dropFirst().dropLast().map { $0 == 0 ? caretX[i] : $0 + x }
                x += text.piece.width
                x += (space(around: last, resolved, in: slot.size).1 + functionSpace[last].after) * full / 100
                caretX.append(x)
                previous = nil
                continue
            }
            var (before, after) = space(around: i, resolved, in: slot.size)
            before += functionSpace[i].before
            after += functionSpace[i].after
            if Self.isNameWithLimit(item), i + 1 < resolved.count {
                after += spaceAfterName(before: slot.items[i + 1], resolved[i + 1], in: slot.size)
            }
            // f(x), δ=, x|: an italic letter before a fence, a bar or a relation gets its italics
            // correction, so its top stays clear of what follows (#119, #171).
            if case .char(let ch) = item, i + 1 < slot.items.count,
               Self.isFenceOrBar(slot.items[i + 1], resolved[i + 1]) || resolved[i + 1].mathClass == .relation {
                after += italicCorrection(ch, style: resolved[i].style, in: slot.size) * 100 / full
            }
            // 1/(2πi)∮: a thin space between an operand and a big operator, as TeX (Ord-Op) (#120).
            if case .template(let t) = item, case .bigOperator = t.kind, i > 0, !Self.isNameWithLimit(slot.items[i - 1]),
               resolved[i - 1].mathClass == .ordinary || resolved[i - 1].mathClass == .close {
                before += spacing.beforeBigOperator * spacing.scale(.operatorSpacing)
            }
            // Define Spacing, Character width: extra space after each character (#157).
            if item.char != nil { after += spacing.characterWidth * sizes.points(slot.size) / full }
            x += before * full / 100
            switch item {
            case .char(let ch):
                let r = resolved[i]
                var cp = charPiece(ch, style: r.style, points: sizes.points(for: ch, in: slot.size))
                cp.colorize(ch.color, runs: true)
                // |f: an italic letter whose ink reaches left of its box moves clear of a fence or
                // bar on its left (#171).
                if i > 0, !cp.ink.isNull, cp.ink.minX < 0, r.style == .variable || r.style == .lcGreek,
                   Self.isFenceOrBar(slot.items[i - 1], resolved[i - 1]) {
                    x -= Double(cp.ink.minX)
                }
                // ½f, xᵢf: and its tail stays clear of a template on its left (#562).
                if i > 0, Self.isNameWithLimit(slot.items[i - 1]), !cp.ink.isNull, cp.ink.minX < 0 {
                    x -= Double(cp.ink.minX) // lim f: the whole thin space stays free (#623)
                } else if let left = previous, slot.items[i - 1].template != nil, !cp.ink.isNull, cp.ink.minX < 0 {
                    x += left.piece.distance(to: cp, at: x - left.x, gap: min(inkGap, -Double(cp.ink.minX)))
                }
                // A prime after a template: x₁′.
                if let left = previous, ch.primeCount > 0 { x += left.piece.distance(to: cp, at: x - left.x, gap: inkGap) }
                let space = spaceBetweenLines(cp, at: x)
                x += space
                caretX[i] += space
                previous = (cp, x)
                if withPrimes != nil, let ends = cp.primes(of: ch) { primesAt[i] = x + ends.lowerBound...x + ends.upperBound }
                // A nudge moves the character only: the pen and the insertion points stay (#219).
                cp.translate(dx: x + (ch.nudge?.dx ?? 0), dy: ch.nudge?.dy ?? 0)
                piece.ink = piece.ink.union(cp.ink)
                itemInk.append(cp.ink)
                piece.ascent = max(piece.ascent, cp.ascent)
                piece.descent = max(piece.descent, cp.descent)
                x += cp.width
                piece.runs += cp.runs
                children.rules += cp.rules
                children.glyphs += cp.glyphs
                children.strokes += cp.strokes
            case .template(let t):
                let base = i > 0 ? itemInk[i - 1] : nil
                // A superscript after an italic letter moves right by its italics correction (#87).
                let italic = i > 0 && (t.kind == .superscript || t.kind == .subSuperscript)
                    ? slot.items[i - 1].char.map { italicCorrection($0, style: resolved[i - 1].style, in: slot.size) } ?? 0
                    : 0
                // Left scripts sit on the item on their right: measure it first.
                // Each slot is laid out one time: two times per level is 2^32 at the depth limit (#510).
                let slots = nextSlots ?? layoutSlots(of: t, path: path, item: place(i))
                nextSlots = nil
                var next = t.kind.isLeftScript ? lines[i + 1]?.text.leftInk : nil
                if next == nil, t.kind.isLeftScript, i + 1 < slot.items.count {
                    switch slot.items[i + 1] {
                    case .char(let ch):
                        next = charPiece(ch, style: resolved[i + 1].style, points: sizes.points(for: ch, in: slot.size)).ink
                    case .template(let n):
                        let s = layoutSlots(of: n, path: path, item: place(i + 1))
                        next = layoutTemplate(n, s, slotSize: slot.size, baseInk: nil, nextInk: nil).ink
                        nextSlots = s
                    }
                }
                var tp = layoutTemplate(t, slots, slotSize: slot.size, baseInk: base, nextInk: next, baseItalic: italic)
                tp.colorize(t.color, runs: false)
                // f√x: the hook of an italic letter stays clear of a template (#562). It can go over a fraction bar, but
                // not far. Scripts on the letter go under and over the hook. The insertion point is after the space.
                if let left = previous, inkGap > 0, slot.items[i - 1].char != nil, Double(left.piece.ink.maxX) > left.piece.width,
                   ![.superscript, .subscript, .subSuperscript].contains(t.kind) {
                    let hook = Double(left.piece.ink.maxX) - left.piece.width
                    let space = max(left.piece.distance(to: tp, at: x - left.x, gap: min(inkGap, hook + inkGap / 2)),
                                    left.x + Double(left.piece.ink.maxX) - x - 2 * inkGap)
                    x += space
                    caretX[i] += space
                }
                let space = spaceBetweenLines(tp, at: x)
                x += space
                caretX[i] += space
                previous = (tp, x)
                tp.translate(dx: x + (t.nudge?.dx ?? 0), dy: t.nudge?.dy ?? 0)
                itemInk.append(tp.ink)
                piece.ink = piece.ink.union(tp.ink)
                piece.ascent = max(piece.ascent, tp.ascent)
                piece.descent = max(piece.descent, tp.descent)
                x += tp.width
                children.merge(tp)
            }
            x += after * full / 100
            caretX.append(x)
        }

        var emptyBox: CGRect?
        // An empty slot is as tall as a Variable letter at the slot size.
        let v = fonts.font(for: .variable, points: points)
        if slot.items.isEmpty {
            piece.ascent = Double(CTFontGetAscent(v))
            piece.descent = Double(CTFontGetDescent(v))
            x = spacing.emptySlotWidth * points / 100
            let inset = spacing.emptySlotInset * points / 100
            let box = CGRect(x: inset, y: 0, width: x - 2 * inset, height: spacing.emptySlotHeight * points / 100)
            emptyBox = box
            piece.ink = box
        } else if !slot.items.contains(where: { $0.char != nil }) {
            // Only templates: keep at least the line height of the slot, so the caret has a size.
            piece.ascent = max(piece.ascent, Double(CTFontGetAscent(v)))
            piece.descent = max(piece.descent, Double(CTFontGetDescent(v)))
        }
        piece.width = x
        if let first = withPrimes?.first {
            caretX = original.gaps(first: first, caretX: caretX, primesAt: primesAt)
            spans = Dictionary(uniqueKeysWithValues: spans.map { (first[$0.key.lowerBound]..<first[$0.key.upperBound], $0.value) })
        }
        piece.slots = [SlotFrame(path: path, size: slot.size, origin: .zero, width: x, ascent: piece.ascent,
                                 descent: piece.descent, caretX: caretX, emptyBox: emptyBox,
                                 piles: original.items.indices.filter { original.items[$0].template?.kind == .pile }, lines: spans)]
        piece.merge(children)
        return piece
    }

    private func layoutSlots(of t: Template, path: SlotPath, item: Int) -> [Piece] {
        t.slots.indices.map { layoutSlot(t.slots[$0], path: path.appending(item: item, slot: $0)) }
    }

    // MARK: Templates

    /// Lays out template `t` with its slots (`layoutSlots`). x = 0 is the template's left edge.
    /// `baseInk` is the ink of the item on the left (scripts), `nextInk` of the item on the right
    /// (left scripts).
    private func layoutTemplate(_ t: Template, _ slots: [Piece], slotSize: SizeRole,
                                baseInk: CGRect?, nextInk: CGRect?, baseItalic: Double = 0) -> Piece {
        if let p = layoutM4(t, slots, slotSize: slotSize) { return p }
        if let p = layoutMore(t, slots, slotSize: slotSize, nextInk: nextInk ?? .zero) { return p }
        let points = sizes.points(slotSize)
        let mf = mathFont(slotSize)
        let c = constants(slotSize)
        switch t.kind {
        case .fraction, .reducedFraction:
            return fraction(num: slots[0], den: slots[1], c: c, points: points,
                            display: t.kind == .fraction && spacing.fullFractionUsesDisplayGaps)
        case .diagonalFraction, .reducedDiagonalFraction:
            return diagonalFraction(num: slots[0], den: slots[1], c: c)
        case .slashFraction:
            return slashFraction(num: slots[0], den: slots[1], slotSize: slotSize, color: t.color)
        case .superscript, .subscript, .subSuperscript:
            return scripts(t.kind, slots, c: c, baseInk: baseInk ?? .zero, italic: baseItalic)
        case .squareRoot:
            return radical(slots[0], index: nil, slotSize: slotSize, font: mf)
        case .nthRoot:
            return radical(slots[0], index: slots[1], slotSize: slotSize, font: mf)
        case .parentheses, .brackets, .braces, .absoluteValue, .fence:
            let f = t.kind.fenceCharacters!
            return fence(open: f.open, close: f.close, slots[0], font: mf, points: points,
                         alignment: t.fenceAlignment ?? .axis)
        default:
            preconditionFailure("laid out by layoutM4")
        }
    }

    private func fraction(num: Piece, den: Piece, c: MathConstants, points: Double, display: Bool) -> Piece {
        var num = num, den = den
        let rule = c.fractionRuleThickness, axis = c.axisHeight
        let shiftUp = display ? c.fractionNumeratorDisplayStyleShiftUp : c.fractionNumeratorShiftUp
        let shiftDown = display ? c.fractionDenominatorDisplayStyleShiftDown : c.fractionDenominatorShiftDown
        let gapNum = display ? c.fractionNumDisplayStyleGapMin : c.fractionNumeratorGapMin
        let gapDen = display ? c.fractionDenomDisplayStyleGapMin : c.fractionDenominatorGapMin
        // Shifts from the MATH table, raised so the ink keeps the minimum gap to the bar.
        let u = max(shiftUp, axis + rule / 2 + gapNum - Double(num.ink.minY))
        let v = max(shiftDown, Double(den.ink.maxY) + gapDen + rule / 2 - axis)
        let overhang = spacing.fractionBarOverhang * points / 100
        let w = max(num.width, den.width) + 2 * overhang
        num.translate(dx: (w - num.width) / 2, dy: u)
        den.translate(dx: (w - den.width) / 2, dy: -v)
        var p = Piece()
        p.width = w
        p.addRule(CGRect(x: 0, y: axis - rule / 2, width: w, height: rule))
        p.merge(num)
        p.merge(den)
        return p
    }

    private func diagonalFraction(num: Piece, den: Piece, c: MathConstants) -> Piece {
        var num = num, den = den
        let axis = c.axisHeight, gap = c.skewedFractionVerticalGap, hgap = c.skewedFractionHorizontalGap
        // Numerator ink just above the axis, denominator ink just below it.
        num.translate(dx: 0, dy: axis + gap / 2 - Double(num.ink.minY))
        den.translate(dx: num.width + hgap, dy: axis - gap / 2 - Double(den.ink.maxY))
        var p = Piece()
        p.width = num.width + hgap + den.width
        let bottom = Double(den.ink.minY), top = Double(num.ink.maxY)
        let x0 = num.width + hgap * 0.15, x1 = num.width + hgap * 0.85
        p.addStroke(Stroke(from: CGPoint(x: x0, y: bottom), to: CGPoint(x: x1, y: top),
                           width: c.fractionRuleThickness))
        p.merge(num)
        p.merge(den)
        return p
    }

    /// `color`: the template's Format > Color, for the slash (a run, which `colorize` leaves to the characters).
    private func slashFraction(num: Piece, den: Piece, slotSize: SizeRole, color: EquationColor? = nil) -> Piece {
        var num = num, den = den
        let points = sizes.points(slotSize)
        let font = fonts.font(for: .text, points: points)
        let line = Self.line("/", font)
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        let advance = Double(CTLineGetTypographicBounds(line, &a, &d, &l))
        let gap = spacing.slashGap * points / 100
        var p = Piece()
        let slashX = num.width + gap
        p.runs.append(GlyphRun(line: line, font: font, style: .text, x: slashX, advance: advance,
                               ascent: Double(a), descent: Double(d), color: color))
        p.ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).offsetBy(dx: slashX, dy: 0)
        p.ascent = Double(a)
        p.descent = Double(d)
        den.translate(dx: slashX + advance + gap, dy: 0)
        p.width = slashX + advance + gap + den.width
        p.merge(num)
        p.merge(den)
        return p
    }

    /// The italics correction of an italic letter (Variable or L.C. Greek style, no font or marks):
    /// the MATH table value of the matching STIX Two Math italic glyph (U+1D44E...), or the drawn
    /// glyph's ink past its advance if that is more (Times Italic f leans far out).
    func italicCorrection(_ ch: Char, style: Style, in slotSize: SizeRole) -> Double {
        guard ch.font == nil, ch.embellishments.isEmpty, style == .variable || style == .lcGreek,
              let math = Self.mathItalic(ch.scalar) else { return 0 }
        let points = sizes.points(for: ch, in: slotSize)
        let mf = MathFontCache.font(size: points)
        let table = mf.glyph(for: Character(math)).map { mf.italicsCorrection(for: $0) } ?? 0
        let line = Self.line(String(Character(ch.scalar)), fonts.font(for: ch, style: style, points: points))
        let advance = Double(CTLineGetTypographicBounds(line, nil, nil, nil))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let overhang = ink.isEmpty ? 0 : Double(ink.maxX) - advance
        return max(0, table, overhang)
    }

    /// True for a fence or a bar: an open or close character ("(" "]" "⟨" ...), a "|" or "‖", or a
    /// fence template.
    static func isFenceOrBar(_ item: Item, _ r: ResolvedChar) -> Bool {
        switch item {
        case .char(let c): r.mathClass == .open || r.mathClass == .close || c.scalar == "|" || c.scalar == "\u{2016}"
        case .template(let t): t.kind.fenceCharacters != nil
        }
    }

    /// Where an accent over an italic letter (Variable or L.C. Greek style, no Style > Other font)
    /// centers, as x from the letter's pen position: the MATH table top accent attachment of the
    /// matching STIX Two Math italic glyph, moved onto the drawn glyph by mapping the STIX ink box
    /// onto the drawn ink box. Without an attachment, the italic skew: the advance center plus half
    /// the italics correction (#171). Nil for other characters.
    func topAccentAttachment(_ ch: Char, style: Style, points: Double) -> Double? {
        guard ch.font == nil, style == .variable || style == .lcGreek, let math = Self.mathItalic(ch.scalar) else { return nil }
        let line = Self.line(String(Character(ch.scalar)), fonts.font(for: ch, style: style, points: points))
        let advance = Double(CTLineGetTypographicBounds(line, nil, nil, nil))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let mf = MathFontCache.font(size: points)
        if !ink.isEmpty, var g = mf.glyph(for: Character(math)), let a = mf.topAccentAttachment(for: g) {
            let stix = CTFontGetBoundingRectsForGlyphs(mf.ctFont, .horizontal, &g, nil, 1)
            if stix.width > 0 {
                return Double(ink.minX) + (a - Double(stix.minX)) * Double(ink.width) / Double(stix.width)
            }
        }
        let table = mf.glyph(for: Character(math)).map { mf.italicsCorrection(for: $0) } ?? 0
        return advance / 2 + table / 2
    }

    /// The Mathematical Italic character for a Latin or lower-case Greek letter.
    static func mathItalic(_ s: Unicode.Scalar) -> Unicode.Scalar? {
        switch s.value {
        case 0x68: return "\u{210E}" // h: Planck constant (the block has a hole there)
        case 0x61...0x7A: return Unicode.Scalar(0x1D44E + s.value - 0x61)
        case 0x41...0x5A: return Unicode.Scalar(0x1D434 + s.value - 0x41)
        case 0x3B1...0x3C9: return Unicode.Scalar(0x1D6FC + s.value - 0x3B1)
        default: return nil
        }
    }

    private func scripts(_ kind: TemplateKind, _ slots: [Piece], c: MathConstants, baseInk: CGRect,
                         italic: Double) -> Piece {
        var p = Piece()
        let sub: Piece? = kind == .superscript ? nil : slots[0]
        let sup: Piece? = kind == .subscript ? nil : slots[kind == .subSuperscript ? 1 : 0]
        let (u, v) = scriptShifts(sup: sup, sub: sub, c: c, baseInk: baseInk)
        var w = 0.0
        // The superscript moves right by the base's italics correction; the subscript does not
        // (OpenType MATH, as in TeX).
        if var s = sup { s.translate(dx: italic, dy: u); w = max(w, italic + s.width); p.merge(s) }
        if var s = sub { s.translate(dx: 0, dy: -v); w = max(w, s.width); p.merge(s) }
        p.width = w + c.spaceAfterScript
        return p
    }

    /// Superscript shift up (u) and subscript shift down (v) for scripts on a base with ink `baseInk`.
    func scriptShifts(sup: Piece?, sub: Piece?, c: MathConstants, baseInk: CGRect) -> (Double, Double) {
        var u = 0.0, v = 0.0
        if let s = sup {
            u = max(c.superscriptShiftUp, Double(baseInk.maxY) - c.superscriptBaselineDropMax,
                    c.superscriptBottomMin - Double(s.ink.minY))
        }
        if let s = sub {
            v = max(c.subscriptShiftDown, Double(s.ink.maxY) - c.subscriptTopMax,
                    c.subscriptBaselineDropMin - Double(baseInk.minY))
        }
        if let a = sup, let b = sub {
            // Keep the minimum gap between the superscript bottom and the subscript top.
            let gap = (u + Double(a.ink.minY)) - (Double(b.ink.maxY) - v)
            if gap < c.subSuperscriptGapMin {
                let need = c.subSuperscriptGapMin - gap
                // First raise the superscript up to its limit, then lower the subscript.
                let raise = max(0, min(need, c.superscriptBottomMaxWithSubscript - (u + Double(a.ink.minY))))
                u += raise
                v += need - raise
            }
        }
        return (u, v)
    }

    private func radical(_ radicand: Piece, index: Piece?, slotSize: SizeRole, font mf: MathFont) -> Piece {
        var rad = radicand
        let c = constants(slotSize)
        let points = sizes.points(slotSize)
        let cap = Double(CTFontGetCapHeight(fonts.font(for: .text, points: points)))
        let rule = c.radicalRuleThickness
        var gap = slotSize == .full ? c.radicalDisplayStyleVerticalGap : c.radicalVerticalGap
        // Content height: the ink, but at least the cap height, so √x and √b match.
        let top = max(Double(rad.ink.maxY), cap), bottom = min(Double(rad.ink.minY), 0)
        let need = top - bottom + gap + rule
        let g = mf.glyph(for: "\u{221A}") ?? 0
        let cons = mf.verticalVariant(for: g, minHeight: need)
        let b = mf.bounds(of: cons)
        // Extra glyph height goes half above, half below (OpenType MATH spec).
        if Double(b.height) > need { gap += (Double(b.height) - need) / 2 }
        let glyphTop = top + gap + rule

        var p = Piece()
        var x = 0.0
        var idx = index
        if var d = idx {
            // Index: kern before, raised from the radical bottom, kern after (negative: overlaps the sign).
            let glyphBottom = glyphTop - Double(b.height)
            let raise = Double(c.radicalDegreeBottomRaisePercent) / 100 * Double(b.height)
            d.translate(dx: c.radicalKernBeforeDegree, dy: glyphBottom + raise - Double(d.ink.minY))
            x = max(0, c.radicalKernBeforeDegree + d.width + c.radicalKernAfterDegree)
            idx = d
        }
        let origin = CGPoint(x: x - Double(b.minX), y: glyphTop - Double(b.maxY))
        let placed = b.offsetBy(dx: origin.x, dy: origin.y)
        p.addGlyph(StretchedGlyph(font: mf, construction: cons, origin: origin, bounds: placed))
        let hgap = spacing.radicalHorizontalGap * points / 100
        let radX = Double(placed.maxX) + hgap
        rad.translate(dx: radX, dy: 0)
        let end = radX + rad.width + hgap
        // The overbar starts inside the sign's top stroke, so they join without a seam.
        p.addRule(CGRect(x: Double(placed.maxX) - rule, y: glyphTop - rule,
                         width: end - Double(placed.maxX) + rule, height: rule))
        p.ascent = max(p.ascent, glyphTop + c.radicalExtraAscender)
        p.width = end
        p.merge(rad)
        if let d = idx {
            p.merge(d)
            p.width = max(p.width, d.width + c.radicalKernBeforeDegree)
        }
        return p
    }

    /// `alignment` (Format > Fence Alignment…, #219): `.axis`: the fence is symmetric about the
    /// math axis; `.content`: it covers just the contents' ink, centered on it; `.centered`: as
    /// `.content`, then the contents move so all of it is centered on the axis.
    private func fence(open: Unicode.Scalar?, close: Unicode.Scalar?, _ content: Piece, font mf: MathFont,
                       points: Double, alignment: FenceAlignment = .axis) -> Piece {
        var content = content
        let c = mf.constants
        let axis = c.axisHeight
        let over = spacing.fenceOverhang * points / 100
        let inkBox = content.ink.isNull ? CGRect(x: 0, y: axis, width: 0, height: 0) : content.ink
        var center = axis, half: Double
        switch alignment {
        case .axis:
            // Symmetric about the axis, covering the content ink plus the overhang.
            half = max(Double(inkBox.maxY) - axis, axis - Double(inkBox.minY)) + over
        case .content:
            half = Double(inkBox.height) / 2 + over
            center = Double(inkBox.midY)
        case .centered:
            half = Double(inkBox.height) / 2 + over
            content.translate(dx: 0, dy: axis - Double(inkBox.midY))
        }
        let need = 2 * half

        var p = Piece()
        func place(_ s: Unicode.Scalar, at x: Double) -> Double {
            let g = mf.glyph(for: Character(s)) ?? 0
            let cons = mf.verticalVariant(for: g, minHeight: need)
            let b = mf.bounds(of: cons)
            var first = cons.glyphs.first?.glyph ?? g
            let advance = Double(CTFontGetAdvancesForGlyphs(mf.ctFont, .horizontal, &first, nil, 1))
            // Center the ink on the math axis (or on the contents, `.content`).
            let origin = CGPoint(x: x, y: center - Double(b.midY))
            let placed = b.offsetBy(dx: origin.x, dy: origin.y)
            p.addGlyph(StretchedGlyph(font: mf, construction: cons, origin: origin, bounds: placed))
            p.ascent = max(p.ascent, Double(placed.maxY))
            p.descent = max(p.descent, -Double(placed.minY))
            return max(advance, Double(placed.maxX) - x)
        }
        let gap = spacing.fenceGap * points / 100
        // Italic ink that reaches out of the content box (the tail of f in |f|) stays inside the
        // fence gap on both sides (#171).
        let inkLeft = content.ink.isNull ? 0 : max(0, -Double(content.ink.minX))
        let inkRight = content.ink.isNull ? 0 : max(0, Double(content.ink.maxX) - content.width)
        let left = open.map { place($0, at: 0) + gap + inkLeft } ?? 0
        content.translate(dx: left, dy: 0)
        let right = close.map { place($0, at: left + content.width + inkRight + gap) + gap + inkRight } ?? 0
        p.width = left + content.width + right
        p.merge(content)
        return p
    }

    // MARK: Helpers

    static func line(_ s: String, _ font: CTFont) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attributes(font)))
    }

    static func attributes(_ font: CTFont) -> [NSAttributedString.Key: Any] {
        [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            // Fill with the context color, so the renderer can pick the color.
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
    }

    /// Space before and after item i, in percent of full size.
    /// Relations and binary operators get their space only in a slot that is not reduced: the
    /// manual says MathType leaves this space out in a smaller slot, for example a subscript
    /// (MathType 5 Mac manual p.103). So `i=1` under a sum is set tight.
    private func space(around i: Int, _ r: [ResolvedChar], in size: SizeRole) -> (Double, Double) {
        let reduced = size == .sub || size == .subSub
        switch r[i].mathClass {
        case .binary:
            let b = spacing.binary * spacing.scale(.operatorSpacing)
            return reduced ? (0, 0) : (b, b)
        case .relation:
            let rel = relationSpace(in: size)
            return (i == 0 ? 0 : rel, i == r.count - 1 ? 0 : rel)
        case .punctuation: return (0, i == r.count - 1 ? 0 : spacing.punctuation * spacing.scale(.nonOperatorSpacing))
        default:
            return (0, 0)
        }
    }

    /// A function name with something under or over it: lim, max, and argmax in the Function style.
    private static func isNameWithLimit(_ item: Item) -> Bool {
        guard case .template(let t) = item, case .limit = t.kind else { return false }
        return t.slots[0].resolved().last?.style == .function
    }

    /// The space after a name with a limit, in percent of full size, as TeX has it after an operator (#92, #623): a thin
    /// space before an operand, and none before a "(", a sign or a script.
    private func spaceAfterName(before next: Item, _ r: ResolvedChar, in size: SizeRole) -> Double {
        guard r.mathClass == .ordinary else { return 0 }
        let thin = spacing.functionArgument * spacing.scale(.nonOperatorSpacing)
        switch next.template?.kind {
        case .superscript?, .subscript?, .subSuperscript?: return 0
        case .fraction?, .reducedFraction?: return thin + spacing.fractionSide * sizes.points(size) / sizes.fullPoints
        default: return thin
        }
    }

    /// The space of a relation, in percent of full size.
    func relationSpace(in size: SizeRole) -> Double {
        size == .sub || size == .subSub ? 0 : spacing.relation * spacing.scale(.operatorSpacing)
    }

    /// The function spaces of each item, in percent of full size:
    /// - sin x: after the name when an operand follows. With scripts on the name (sin²x),
    ///   the space goes after the scripts, not between the name and its exponent (#151).
    /// - 2 sin x, θ cos θ: before a recognized name when an operand comes before it, as TeX puts
    ///   a thin space between Ord and Op (#152). Not twice: a name right after another name or
    ///   its scripts already has the space after those.
    private func functionSpaces(_ slot: Slot, _ r: [ResolvedChar]) -> [(before: Double, after: Double)] {
        var out = [(before: Double, after: Double)](repeating: (0, 0), count: r.count)
        let thin = spacing.functionArgument * spacing.scale(.nonOperatorSpacing)
        func isOperand(_ j: Int) -> Bool { j < r.count && (r[j].mathClass == .ordinary || r[j].mathClass == .open) }
        func isScripts(_ j: Int) -> Bool {
            guard j < slot.items.count else { return false }
            guard case .template(let t) = slot.items[j] else { return slot.items[j].char!.primeCount > 0 } // log₂′
            return t.kind == .superscript || t.kind == .subscript || t.kind == .subSuperscript
        }
        // Where each function name (and its scripts) ends, with its space after.
        var spaced = [Bool](repeating: false, count: r.count)
        for i in r.indices where r[i].endsFunction {
            var end = i
            while isScripts(end + 1) { end += 1 }
            if isOperand(end + 1) { out[end].after += thin; spaced[end] = true }
        }
        for i in r.indices where i > 0 && slot.items[i].char?.style == nil && r[i].style == .function
            && (r[i - 1].style != .function || r[i - 1].endsFunction) {
            if Self.isNameWithLimit(slot.items[i - 1]) { continue } // lim sin x: it has the space already
            let prev = r[i - 1].mathClass
            if (prev == .ordinary || prev == .close) && !spaced[i - 1] { out[i].before += thin }
        }
        return out
    }
}

/// A laid-out part (a slot or a template) in its own coordinates.
struct Piece {
    var runs: [GlyphRun] = []
    var rules: [Rule] = []
    var glyphs: [StretchedGlyph] = []
    var strokes: [Stroke] = []
    var slots: [SlotFrame] = []
    var width = 0.0
    var ascent = 0.0
    var descent = 0.0
    var ink = CGRect.null
    /// From x to x: the bar, arrow or brace over and under this character or template itself, not one in a slot of it.
    private(set) var overLine: ClosedRange<Double>?
    private(set) var underLine: ClosedRange<Double>?

    mutating func addLine(over: Bool, from a: Double, to b: Double) {
        let old = over ? overLine : underLine
        let new = min(a, b, old?.lowerBound ?? a)...max(a, b, old?.upperBound ?? b)
        if over { overLine = new } else { underLine = new }
    }

    /// Gives `color` to the parts that have none: the runs too when `runs` is true. A colored
    /// character colors its glyph and its marks; a colored template its own lines and glyphs (#164).
    mutating func colorize(_ color: EquationColor?, runs colorRuns: Bool) {
        guard let color else { return }
        if colorRuns { for i in runs.indices where runs[i].color == nil { runs[i].color = color } }
        for i in rules.indices where rules[i].color == nil { rules[i].color = color }
        for i in glyphs.indices where glyphs[i].color == nil { glyphs[i].color = color }
        for i in strokes.indices where strokes[i].color == nil { strokes[i].color = color }
    }

    mutating func translate(dx: Double, dy: Double) {
        for i in runs.indices { runs[i].x += dx; runs[i].y += dy }
        for i in rules.indices { rules[i].rect = rules[i].rect.offsetBy(dx: dx, dy: dy) }
        for i in glyphs.indices {
            glyphs[i].origin.x += dx; glyphs[i].origin.y += dy
            glyphs[i].bounds = glyphs[i].bounds.offsetBy(dx: dx, dy: dy)
        }
        for i in strokes.indices {
            strokes[i].from.x += dx; strokes[i].from.y += dy
            strokes[i].to.x += dx; strokes[i].to.y += dy
        }
        for i in slots.indices {
            slots[i].origin.x += dx; slots[i].origin.y += dy
            slots[i].caretX = slots[i].caretX.map { $0 + dx }
            slots[i].emptyBox = slots[i].emptyBox?.offsetBy(dx: dx, dy: dy)
            slots[i].lines = slots[i].lines.mapValues { $0.map { $0.lowerBound + dx...$0.upperBound + dx } }
        }
        if !ink.isNull { ink = ink.offsetBy(dx: dx, dy: dy) }
        overLine = overLine.map { $0.lowerBound + dx...$0.upperBound + dx }
        underLine = underLine.map { $0.lowerBound + dx...$0.upperBound + dx }
        ascent += dy
        descent -= dy
    }

    /// Adds the drawing and slots of `other` (already placed) and grows the box.
    /// Width is not changed: the caller sets it.
    mutating func merge(_ other: Piece) {
        runs += other.runs
        rules += other.rules
        glyphs += other.glyphs
        strokes += other.strokes
        slots += other.slots
        ink = ink.union(other.ink)
        ascent = max(ascent, other.ascent)
        descent = max(descent, other.descent)
    }

    /// A space has no glyph ink: give it a zero-height ink on the baseline, as wide as its
    /// advance, so templates that place by ink (scripts, fractions, radicals) get finite
    /// numbers. A null ink there gave infinite sizes and a trap in GlyphConstruction (#104).
    mutating func inkOnBaselineIfNone() {
        if ink.isNull { ink = CGRect(x: 0, y: 0, width: width, height: 0) }
    }

    mutating func addRule(_ r: CGRect) {
        rules.append(Rule(rect: r))
        ink = ink.union(r)
        ascent = max(ascent, Double(r.maxY))
        descent = max(descent, -Double(r.minY))
    }

    mutating func addGlyph(_ g: StretchedGlyph) {
        glyphs.append(g)
        ink = ink.union(g.bounds)
        ascent = max(ascent, Double(g.bounds.maxY))
        descent = max(descent, -Double(g.bounds.minY))
    }

    mutating func addStroke(_ s: Stroke) {
        strokes.append(s)
        let r = CGRect(x: min(s.from.x, s.to.x), y: min(s.from.y, s.to.y),
                       width: abs(s.to.x - s.from.x), height: abs(s.to.y - s.from.y))
            .insetBy(dx: -s.width / 2, dy: -s.width / 2)
        ink = ink.union(r)
        ascent = max(ascent, Double(r.maxY))
        descent = max(descent, -Double(r.minY))
    }
}

/// One MathFont per point size, shared (the MATH table is parsed once per font file).
enum MathFontCache {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var fonts: [Double: MathFont] = [:]
    nonisolated(unsafe) private static var maker: @Sendable (Double) throws -> MathFont = { try MathFont(size: $0) }
    /// Makes the font of one size. Tests replace it.
    static var make: @Sendable (Double) throws -> MathFont {
        get { lock.withLock { maker } }
        set { lock.withLock { maker = newValue } }
    }

    static func font(size: Double) -> MathFont {
        let (cached, maker) = lock.withLock { (fonts[size], maker) }
        if let cached { return cached }
        // Made outside the lock (#381): making a font asks the font server over synchronous XPC,
        // and a call that never came back held every other size behind this lock. Two threads
        // may both make the same size; the first one stored wins.
        let made: MathFont
        do {
            made = try maker(size)
        } catch {
            // STIX Two Math ships with macOS (docs/archive/phase2-plan.md); without it no template can
            // be laid out. The app and mtr check `MathFont.problem()` first and stop with a message
            // (#294), so this is reached only if the font goes away while the app runs.
            fatalError(MathFont.problem() ?? "STIX Two Math not loadable: \(error)")
        }
        return lock.withLock {
            if let first = fonts[size] { return first }
            fonts[size] = made
            return made
        }
    }
}
