// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Foundation
import MathCore

/// M4 layouts: big operators, bars, accents, labeled arrows, matrices, piles,
/// boxes, and characters with embellishments. Vertical numbers come from the
/// STIX Two Math MATH constants at the slot's size; the rest is in `Spacing`.
extension LinearLayout {
    /// The layout of an M4 template, or nil for the M2 kinds.
    func layoutM4(_ t: Template, _ slots: [Piece], slotSize: SizeRole) -> Piece? {
        let points = sizes.points(slotSize)
        switch t.kind {
        case .bigOperator(let op, let limits):
            return bigOperator(op, limits, slots, slotSize: slotSize)
        case .bar(let kind):
            return bar(kind, slots[0], slotSize: slotSize)
        case .accent(let kind):
            // One italic letter under the accent: its top accent attachment (#171).
            var attach: Double?
            if !kind.isBelow, t.slots[0].items.count == 1, let ch = t.slots[0].items[0].char {
                let r = t.slots[0].resolved()[0]
                attach = topAccentAttachment(ch, style: r.style, points: sizes.points(for: ch, in: t.slots[0].size))
            }
            return accent(kind, slots[0], slotSize: slotSize, attach: attach)
        case .labeledArrow(let kind, let labels):
            return labeledArrow(kind, labels, slots, slotSize: slotSize)
        case .matrix(let rows, let columns):
            return grid(slots, t, rows: rows, columns: columns, alignment: { t.alignment(column: $0) },
                        rowSpacing: spacing.matrixRowSpacing, columnGap: spacing.matrixColumnSpacing * points / 100,
                        slotSize: slotSize)
        case .pile:
            return grid(slots, t, rows: slots.count, columns: 1, alignment: { _ in t.alignment() },
                        rowSpacing: spacing.lineSpacing, columnGap: 0, slotSize: slotSize)
        case .box(let sides):
            return box(sides, slots[0], slotSize: slotSize)
        case .limit(let p):
            return limit(p, slots, slotSize: slotSize)
        default:
            return nil
        }
    }

    /// The size role of a big operator glyph: Symbol in a Full slot, Sub-symbol in smaller slots.
    public static func operatorRole(in slotSize: SizeRole) -> SizeRole {
        slotSize == .full ? .symbol : .subSymbol
    }

    // MARK: Big operators

    private func bigOperator(_ op: BigOperator, _ limits: Limits, _ slots: [Piece], slotSize: SizeRole) -> Piece {
        let points = sizes.points(slotSize)
        let c = constants(slotSize)
        let of = MathFontCache.font(size: sizes.points(Self.operatorRole(in: slotSize)))
        let g = of.glyph(for: Character(op.scalar)) ?? 0
        let cons = of.verticalVariant(for: g, minHeight: spacing.bigOperatorMinHeight * points / 100)
        let b = of.bounds(of: cons)
        var first = cons.glyphs.first?.glyph ?? g
        let advance = max(Double(CTFontGetAdvancesForGlyphs(of.ctFont, .horizontal, &first, nil, 1)), Double(b.maxX))
        let italic = op.isIntegral ? of.italicsCorrection(for: first) : 0
        // The operator ink is centered on the math axis.
        let dy = c.axisHeight - Double(b.midY)

        var operand = slots[0]
        let lower: Piece? = limits.limitCount >= 1 ? slots[1] : nil
        let upper: Piece? = limits.limitCount == 2 ? slots[2] : nil
        var p = Piece()
        var opX = 0.0
        var columnEnd: Double
        if limits.isUnderOver {
            let w = max(advance, lower?.width ?? 0, upper?.width ?? 0)
            opX = (w - advance) / 2
            columnEnd = w
            let opInk = b.offsetBy(dx: opX, dy: dy)
            if var u = upper {
                let rise = max(Double(opInk.maxY) + c.upperLimitGapMin - Double(u.ink.minY),
                               Double(opInk.maxY) + c.upperLimitBaselineRiseMin)
                u.translate(dx: (w - u.width) / 2 + italic / 2, dy: rise)
                p.merge(u)
            }
            if var l = lower {
                let drop = max(Double(l.ink.maxY) + c.lowerLimitGapMin - Double(opInk.minY),
                               c.lowerLimitBaselineDropMin - Double(opInk.minY))
                l.translate(dx: (w - l.width) / 2 - italic / 2, dy: -drop)
                p.merge(l)
            }
        } else {
            columnEnd = advance
            let opInk = b.offsetBy(dx: 0, dy: dy)
            if limits != .none {
                let (u, v) = scriptShifts(sup: upper, sub: lower, c: c, baseInk: opInk)
                // Integrals lean right: the lower limit moves left by the italic correction.
                if var s = upper {
                    s.translate(dx: advance, dy: u)
                    columnEnd = max(columnEnd, advance + s.width)
                    p.merge(s)
                }
                if var s = lower {
                    s.translate(dx: advance - italic, dy: -v)
                    columnEnd = max(columnEnd, advance - italic + s.width)
                    p.merge(s)
                }
                columnEnd += c.spaceAfterScript
            }
        }
        let origin = CGPoint(x: opX, y: dy)
        p.addGlyph(StretchedGlyph(font: of, construction: cons, origin: origin, bounds: b.offsetBy(dx: opX, dy: dy)))
        let gap = spacing.bigOperatorGap * points / 100
        operand.translate(dx: columnEnd + gap, dy: 0)
        p.width = columnEnd + gap + operand.width
        p.merge(operand)
        return p
    }

    /// Over- and under-scripts centered on a base (lim under a function name),
    /// with the MATH limit gaps.
    func limit(_ p: ScriptPlacement, _ slots: [Piece], slotSize: SizeRole) -> Piece {
        let c = constants(slotSize)
        var base = slots[0]
        let under: Piece? = p == .over ? nil : slots[1]
        let over: Piece? = p == .over ? slots[1] : (p == .overUnder ? slots[2] : nil)
        let w = max(base.width, under?.width ?? 0, over?.width ?? 0)
        base.translate(dx: (w - base.width) / 2, dy: 0)
        let ink = base.ink.isNull ? CGRect(x: 0, y: 0, width: w, height: 0) : base.ink
        var piece = Piece()
        if var o = over {
            let rise = max(Double(ink.maxY) + c.upperLimitGapMin - Double(o.ink.minY),
                           Double(ink.maxY) + c.upperLimitBaselineRiseMin)
            o.translate(dx: (w - o.width) / 2, dy: rise)
            piece.merge(o)
        }
        if var u = under {
            let drop = max(Double(u.ink.maxY) + c.lowerLimitGapMin - min(Double(ink.minY), 0),
                           c.lowerLimitBaselineDropMin - min(Double(ink.minY), 0))
            u.translate(dx: (w - u.width) / 2, dy: -drop)
            piece.merge(u)
        }
        piece.width = w
        piece.merge(base)
        return piece
    }

    // MARK: Bars and accents

    private func bar(_ kind: BarKind, _ content: Piece, slotSize: SizeRole) -> Piece {
        let points = sizes.points(slotSize)
        let c = constants(slotSize)
        var p = Piece()
        p.width = content.width
        switch kind {
        case .over, .overDouble: p.addLine(over: true, from: 0, to: content.width)
        case .under, .underDouble: p.addLine(over: false, from: 0, to: content.width)
        default: break
        }
        let ink = content.ink.isNull ? CGRect(x: 0, y: 0, width: content.width, height: 0) : content.ink
        let w = content.width
        switch kind {
        case .over, .overDouble:
            let t = c.overbarRuleThickness, gap = c.overbarVerticalGap
            var y = Double(ink.maxY) + gap
            for _ in 0..<(kind == .over ? 1 : 2) {
                p.addRule(CGRect(x: 0, y: y, width: w, height: t))
                y += t + gap
            }
            p.ascent = max(p.ascent, y - gap + c.overbarExtraAscender)
        case .under, .underDouble:
            let t = c.underbarRuleThickness, gap = c.underbarVerticalGap
            var y = min(Double(ink.minY), 0) - gap
            for _ in 0..<(kind == .under ? 1 : 2) {
                p.addRule(CGRect(x: 0, y: y - t, width: w, height: t))
                y -= t + gap
            }
            p.descent = max(p.descent, -(y + gap) + c.underbarExtraDescender)
        case .strikeHorizontal, .strikeX, .strikeUp, .strikeDown:
            let t = spacing.strikeThickness * points / 100
            let lo = CGPoint(x: ink.minX, y: ink.minY), hi = CGPoint(x: ink.maxX, y: ink.maxY)
            if kind == .strikeHorizontal {
                p.addStroke(Stroke(from: CGPoint(x: ink.minX, y: c.axisHeight), to: CGPoint(x: ink.maxX, y: c.axisHeight), width: t))
            }
            if kind == .strikeUp || kind == .strikeX { p.addStroke(Stroke(from: lo, to: hi, width: t)) }
            if kind == .strikeDown || kind == .strikeX {
                p.addStroke(Stroke(from: CGPoint(x: lo.x, y: hi.y), to: CGPoint(x: hi.x, y: lo.y), width: t))
            }
        }
        p.merge(content)
        return p
    }

    private func accent(_ kind: AccentKind, _ content: Piece, slotSize: SizeRole, attach: Double? = nil) -> Piece {
        var content = content
        let points = sizes.points(slotSize)
        let mf = mathFont(slotSize)
        let g = mf.glyph(for: Character(kind.scalar)) ?? 0
        let ink0 = content.ink.isNull ? CGRect(x: 0, y: 0, width: content.width, height: 0) : content.ink
        let cons = mf.horizontalAccentVariant(for: g, baseWidth: content.width)
        let b = mf.bounds(of: cons)
        let w = max(content.width, Double(b.width))
        content.translate(dx: (w - content.width) / 2, dy: 0)
        let ink = ink0.offsetBy(dx: (w - content.width) / 2, dy: 0)
        let gap = spacing.embellishmentGap * points / 100
        let y = kind.isBelow ? min(Double(ink.minY), 0) - gap - Double(b.maxY) : Double(ink.maxY) + gap - Double(b.minY)
        let cx = attach.map { $0 + (w - content.width) / 2 } ?? Double(ink.midX)
        let origin = CGPoint(x: cx - Double(b.midX), y: y)
        var p = Piece()
        p.addGlyph(StretchedGlyph(font: mf, construction: cons, origin: origin,
                                  bounds: b.offsetBy(dx: origin.x, dy: origin.y)))
        if ![.tilde, .hat, .arc].contains(kind) {
            p.addLine(over: !kind.isBelow, from: Double(b.minX + origin.x), to: Double(b.maxX + origin.x))
        }
        p.width = w
        p.merge(content)
        return p
    }

    // MARK: Labeled arrows

    private func labeledArrow(_ kind: ArrowKind, _ labels: ArrowLabels, _ slots: [Piece], slotSize: SizeRole) -> Piece {
        let points = sizes.points(slotSize)
        let mf = mathFont(slotSize)
        let axis = mf.constants.axisHeight
        let upper: Piece? = labels == .lower ? nil : slots[0]
        let lower: Piece? = labels == .upper ? nil : slots[labels == .both ? 1 : 0]
        let labelWidth = max(upper?.width ?? 0, lower?.width ?? 0)
        let length = max(labelWidth + 2 * spacing.labeledArrowPadding * points / 100,
                         spacing.labeledArrowMinLength * points / 100)
        let side = spacing.arrowSideSpace * points / 100

        // Build the arrows, top first.
        let parts = kind.parts.map { part -> (GlyphConstruction, CGRect) in
            let g = mf.glyph(for: Character(part.scalar)) ?? 0
            let cons = mf.horizontalVariant(for: g, minWidth: length * part.length)
            return (cons, mf.bounds(of: cons))
        }
        let w = max(length, parts.map { Double($0.1.width) }.max() ?? 0)
        let stackGap = spacing.arrowStackGap * points / 100
        var p = Piece()
        var arrowsInk = CGRect.null
        for (k, (cons, b)) in parts.enumerated() {
            let y: Double
            if parts.count == 1 {
                y = axis - Double(b.midY)
            } else if k == 0 {
                y = axis + stackGap / 2 - Double(b.minY)
            } else {
                y = axis - stackGap / 2 - Double(b.maxY)
            }
            let origin = CGPoint(x: side + (w - Double(b.width)) / 2 - Double(b.minX), y: y)
            let placed = b.offsetBy(dx: origin.x, dy: origin.y)
            arrowsInk = arrowsInk.union(placed)
            p.addGlyph(StretchedGlyph(font: mf, construction: cons, origin: origin, bounds: placed))
        }
        let gap = spacing.arrowLabelGap * points / 100
        if var u = upper {
            u.translate(dx: side + (w - u.width) / 2, dy: Double(arrowsInk.maxY) + gap - Double(u.ink.minY))
            p.merge(u)
        }
        if var l = lower {
            l.translate(dx: side + (w - l.width) / 2, dy: Double(arrowsInk.minY) - gap - Double(l.ink.maxY))
            p.merge(l)
        }
        p.width = w + 2 * side
        return p
    }

    // MARK: Matrices and piles

    /// Cells row by row, each row on its own baseline, columns aligned. Align At = / Align At .
    /// line up the cells of a column at their split point (`Slot.alignmentSplit`). Each cell
    /// sits in its row at the row's top, baseline or bottom (`Template.rowAlignment`). The grid
    /// is centered on the math axis (MathType "Align At Center", the default), or has the
    /// baseline of its first (Top) or last (Bottom) row on the baseline (#164).
    private func grid(_ cells: [Piece], _ t: Template, rows: Int, columns: Int, alignment: (Int) -> HAlignment,
                      rowSpacing: Double, columnGap: Double, slotSize: SizeRole) -> Piece {
        let points = sizes.points(slotSize)
        let axis = mathFont(slotSize).constants.axisHeight
        let minGap = spacing.minimumGap * points / 100
        func cell(_ r: Int, _ c: Int) -> Piece { cells[r * columns + c] }
        // Align At = / .: the x of the split point in each cell, from the cell's own frame.
        func splitX(_ r: Int, _ c: Int) -> Double? {
            let piece = cell(r, c)
            guard let k = t.slots[r * columns + c].alignmentSplit(for: alignment(c)),
                  let frame = piece.slots.first, k < frame.caretX.count else { return nil }
            return frame.caretX[k] - frame.origin.x
        }
        let leftW = (0..<columns).map { c in (0..<rows).map { splitX($0, c) ?? 0 }.max() ?? 0 }
        // A line that starts with its =, below x = y: the space that the = has after an x, so that the signs line up (#542).
        func lead(_ r: Int, _ c: Int) -> Double {
            let slot = t.slots[r * columns + c]
            guard alignment(c) == .equals, leftW[c] > 0, !slot.isEmpty, slot.alignmentSplit(for: .equals) == 0,
                  slot.resolved()[0].mathClass == .relation else { return 0 }
            return relationSpace(in: slot.size) * sizes.fullPoints / 100
        }
        var colW = (0..<columns).map { c in
            alignment(c).splits
                ? leftW[c] + ((0..<rows).map { lead($0, c) + cell($0, c).width - (splitX($0, c) ?? 0) }.max() ?? 0)
                : (0..<rows).map { cell($0, c).width }.max() ?? 0
        }
        var rowA = (0..<rows).map { r in (0..<columns).map { cell(r, $0).ascent }.max() ?? 0 }
        var rowD = (0..<rows).map { r in (0..<columns).map { cell(r, $0).descent }.max() ?? 0 }
        // Matrix dialog, Equal column widths / Equal row heights (#164): every column as wide
        // as the widest, every row as tall as the tallest.
        if t.equalColumnWidths { colW = Array(repeating: colW.max() ?? 0, count: columns) }
        if t.equalRowHeights {
            rowA = Array(repeating: rowA.max() ?? 0, count: rows)
            rowD = Array(repeating: rowD.max() ?? 0, count: rows)
        }
        var rowY = [0.0]
        for r in 1..<max(rows, 1) {
            // Format > Line Spacing… on a pile line: its own spacing from the line above (#219).
            var spacingAbove = rowSpacing
            if case .pile = t.kind, let s = t.slots[r].lineSpacing, s.isFinite { spacingAbove = min(max(s, 0), 1000) }
            rowY.append(rowY[r - 1] - max(spacingAbove * points / 100, rowD[r - 1] + rowA[r] + minGap))
        }
        let top = rowA[0], bottom = rowY[rows - 1] - rowD[rows - 1]
        let shift: Double = switch t.verticalAlignment {
        case .top: 0
        case .center: axis - (top + bottom) / 2
        case .bottom: -rowY[rows - 1]
        }
        var colX = [0.0]
        for c in 1..<max(columns, 1) { colX.append(colX[c - 1] + colW[c - 1] + columnGap) }
        var p = Piece()
        for r in 0..<rows {
            for c in 0..<columns {
                var piece = cell(r, c)
                let free = colW[c] - piece.width
                let dx: Double = switch alignment(c) {
                case .left: 0
                case .center: free / 2
                case .right: free
                case .equals, .decimal: leftW[c] - (splitX(r, c) ?? 0) + lead(r, c)
                }
                let dy: Double = switch t.rowAlignment(r) {
                case .baseline: 0
                case .top: rowA[r] - piece.ascent
                case .bottom: piece.descent - rowD[r]
                }
                piece.translate(dx: colX[c] + dx, dy: rowY[r] + dy + shift)
                p.merge(piece)
            }
        }
        p.ascent = max(p.ascent, top + shift)
        p.descent = max(p.descent, -(bottom + shift))
        p.width = (colX.last ?? 0) + (colW.last ?? 0)
        // Partition lines (#164), in the middle of the gap between two columns or two rows,
        // across the whole grid.
        let thick = spacing.matrixLineThickness * points / 100
        for c in 0..<max(columns - 1, 0) where t.columnLine(c) != .none {
            let x = colX[c] + colW[c] + columnGap / 2 - thick / 2
            for r in Self.lineRects(t.columnLine(c), along: CGRect(x: x, y: bottom + shift, width: thick, height: top - bottom),
                                    thickness: thick) { p.addRule(r) }
        }
        for r in 0..<max(rows - 1, 0) where t.rowLine(r) != .none {
            let y = ((rowY[r] - rowD[r]) + (rowY[r + 1] + rowA[r + 1])) / 2 + shift - thick / 2
            for rect in Self.lineRects(t.rowLine(r), along: CGRect(x: 0, y: y, width: p.width, height: thick),
                                       thickness: thick) { p.addRule(rect) }
        }
        return p
    }

    /// A partition line as filled rectangles: one for solid, dashes of 4 thicknesses with gaps
    /// of 2 for dashed, squares with gaps of 2 thicknesses for dotted (best guess, not
    /// verified on 6.7h). `rect` is the whole line; its long side gives the direction.
    static func lineRects(_ line: MatrixLine, along rect: CGRect, thickness t: Double) -> [CGRect] {
        let (on, off): (Double, Double)
        switch line {
        case .none: return []
        case .solid: return [rect]
        case .dashed: (on, off) = (4 * t, 2 * t)
        case .dotted: (on, off) = (t, 2 * t)
        }
        guard on > 0 else { return [rect] }
        let vertical = rect.height > rect.width
        let length = Double(vertical ? rect.height : rect.width)
        var out: [CGRect] = []
        var s = 0.0
        while s < length {
            let l = min(on, length - s)
            out.append(vertical ? CGRect(x: rect.minX, y: rect.minY + s, width: rect.width, height: l)
                                : CGRect(x: rect.minX + s, y: rect.minY, width: l, height: rect.height))
            s += on + off
        }
        return out
    }

    // MARK: Boxes

    private func box(_ sides: BoxSides, _ content: Piece, slotSize: SizeRole) -> Piece {
        var content = content
        let points = sizes.points(slotSize)
        let t = spacing.boxStrokeThickness * points / 100
        let gap = spacing.boxGap * points / 100
        let cap = Double(CTFontGetCapHeight(fonts.font(for: .text, points: points)))
        let ink = content.ink.isNull ? CGRect(x: 0, y: 0, width: content.width, height: cap) : content.ink
        let top = max(Double(ink.maxY), cap) + gap, bottom = min(Double(ink.minY), 0) - gap
        // Italic ink that leaves the content box (f) keeps the gap to the lines too, as in a fence (#562).
        let left = sides.contains(.left) ? t + gap + max(0, -Double(ink.minX)) : 0
        let right = left + content.width + (sides.contains(.right) ? gap + max(0, Double(ink.maxX) - content.width) : 0)
        content.translate(dx: left, dy: 0)
        var p = Piece()
        if sides.contains(.left) { p.addRule(CGRect(x: 0, y: bottom - t, width: t, height: top - bottom + 2 * t)) }
        if sides.contains(.right) { p.addRule(CGRect(x: right, y: bottom - t, width: t, height: top - bottom + 2 * t)) }
        let x0 = sides.contains(.left) ? 0 : left, x1 = sides.contains(.right) ? right + t : right
        if sides.contains(.top) { p.addRule(CGRect(x: x0, y: top, width: x1 - x0, height: t)) }
        if sides.contains(.bottom) { p.addRule(CGRect(x: x0, y: bottom - t, width: x1 - x0, height: t)) }
        p.width = right + (sides.contains(.right) ? t : 0)
        p.merge(content)
        return p
    }

    // MARK: Characters and embellishments

    /// The character to ask `font` for, so the drawn shape is the Unicode reference shape of the
    /// stored code point. The Symbol font maps the two phis the pre-Unicode-3.0 way: U+03D5 gets
    /// the loopy "phi1" glyph and U+03C6 the stroked "phi". Swap them there, so U+03D5 (Cmd+G, F,
    /// LaTeX \phi) draws stroked and U+03C6 (Cmd+G, J, \varphi) loopy, as in STIX and the export (#154).
    static func drawnScalar(_ ch: Char, in font: CTFont) -> Unicode.Scalar {
        let s = AutoStyle.displayScalar(ch)
        guard s == "\u{03D5}" || s == "\u{03C6}", CTFontCopyPostScriptName(font) as String == "Symbol" else { return s }
        return s == "\u{03D5}" ? "\u{03C6}" : "\u{03D5}"
    }

    /// One character at x = 0 with its marks: primes after (back prime before),
    /// marks over and under stacked outward from the ink, strikes across the ink.
    func charPiece(_ ch: Char, style: Style, points: Double) -> Piece {
        var p = Piece()
        var x = 0.0
        let isPrime = ch.primeCount > 0
        let mf = ch.embellishments.isEmpty && !isPrime ? nil : MathFontCache.font(size: points)
        // Define Spacing, Prime height: primes move up by the change from the factory value (#157).
        let primeRaise = spacing.primeRaise * points / 100

        @discardableResult
        func run(_ s: String, _ font: CTFont, _ style: Style, inkMetrics: Bool, dy: Double = 0) -> CGRect {
            let (run, placed) = Self.glyphRun(s, font, style, x: x, dy: dy, inkMetrics: inkMetrics)
            p.runs.append(run)
            p.ink = p.ink.union(placed)
            p.ascent = max(p.ascent, run.ascent)
            p.descent = max(p.descent, run.descent)
            x += run.advance
            return placed
        }

        let marks = ch.embellishments
        if let mf {
            for e in marks where e.placement == .before { run(String(Character(e.scalar!)), mf.ctFont, .extraMath, inkMetrics: true) }
        }
        let charStart = x
        let charInk: CGRect
        if isPrime, let mf { // the same glyph as the mark (#602)
            charInk = run(String(Character(ch.scalar)), mf.ctFont, .extraMath, inkMetrics: true, dy: primeRaise)
        } else {
            let font = fonts.font(for: ch, style: style, points: points)
            charInk = run(String(Character(Self.drawnScalar(ch, in: font))), font, style, inkMetrics: false)
        }
        let letter = p.runs[p.runs.count - 1]
        // MathType spaces have their own width, whatever the font gives (#90).
        if let w = ch.scalar == Slot.alignmentMark ? 0 : MathSpace.width(of: ch.scalar, points: points), let last = p.runs.indices.last {
            x += w - p.runs[last].advance
            p.runs[last].advance = w
            p.runs[last].isExplicitSpace = true
        }
        guard let mf else { p.width = x; p.inkOnBaselineIfNone(); return p }
        for (n, e) in marks.filter({ $0.placement == .after }).enumerated() {
            // f′: the first prime stays clear of the hook of the letter (#562).
            if n == 0, Double(p.ink.maxX) > x {
                let (run, ink) = Self.glyphRun(String(Character(e.scalar!)), mf.ctFont, .extraMath, x: 0, dy: primeRaise, inkMetrics: true)
                x += p.distance(to: Piece(runs: [run], ink: ink), at: x, gap: min(spacing.inkGap * points / 100, Double(p.ink.maxX) - x))
            }
            run(String(Character(e.scalar!)), mf.ctFont, .extraMath, inkMetrics: true, dy: primeRaise)
        }

        addMarks(marks, to: &p, base: charInk.isNull ? CGRect(x: 0, y: 0, width: x, height: 0) : charInk,
                 letter: charInk.isNull ? nil : Piece(runs: [letter], ink: charInk), style: style, points: points,
                 // Marks over an italic letter center on its top accent attachment (#171).
                 attach: topAccentAttachment(ch, style: style, points: points).map { $0 + charStart })
        p.width = x
        p.inkOnBaselineIfNone()
        return p
    }

    /// `s` as one run at `x`, and its ink there (null for a space).
    static func glyphRun(_ s: String, _ font: CTFont, _ style: Style, x: Double, dy: Double, inkMetrics: Bool) -> (GlyphRun, CGRect) {
        let line = Self.line(s, font)
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        let advance = Double(CTLineGetTypographicBounds(line, &a, &d, &l))
        let glyphInk = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let placed = glyphInk.isEmpty ? CGRect.null : glyphInk.offsetBy(dx: x, dy: dy)
        // Primes come from the math font, whose line metrics are much taller than
        // a letter's; they count with their ink only.
        let asc = inkMetrics ? max(0, Double(placed.isNull ? 0 : placed.maxY)) : Double(a)
        let desc = inkMetrics ? max(0, -Double(placed.isNull ? 0 : placed.minY)) : Double(d)
        return (GlyphRun(line: line, font: font, style: style, x: x, y: dy, advance: advance, ascent: asc, descent: desc), placed)
    }

    /// Draws the marks over, under and across a character with the ink `base` into `p`. `attach`: the x
    /// over which the marks over it center; nil: the middle of the ink. `letter`: the character with no marks, for its bars.
    func addMarks(_ marks: [Embellishment], to p: inout Piece, base: CGRect, letter: Piece? = nil, style: Style, points: Double, attach: Double?) {
        let mf = MathFontCache.font(size: points)
        let gap = spacing.embellishmentGap * points / 100
        // Italic letters lean right: marks over them move right, marks under them left.
        let lean = (style == .variable || style == .lcGreek) ? FontTable.slant * Double(base.height) / 2 : 0
        var top = Double(base.maxY), bottom = min(Double(base.minY), 0)
        for e in marks where e.placement == .over || e.placement == .under {
            guard let g = mf.glyph(for: Character(e.scalar!)) else { continue }
            let over = e.placement == .over
            // A bar or an arrow is as long as the letter is wide, so those of two letters do not run together (#571, #586).
            let slant = style == .variable || style == .lcGreek ? FontTable.slant : 0
            let ends = !e.stretches ? nil : letter?.extent(atTop: over, slant: slant) ?? Double(base.minX)...Double(base.maxX)
            // The font has few lengths of an arrow: the nearest one, as for the arrow templates (#422).
            let cons = ends.map { mf.horizontalAccentVariant(for: g, baseWidth: $0.upperBound - $0.lowerBound) } ?? mf.horizontalVariant(for: g, minWidth: 0)
            let b = mf.bounds(of: cons)
            let cx = over ? (attach ?? Double(base.midX) + lean) : Double(base.midX) - lean
            let origin = CGPoint(x: cx - Double(b.midX),
                                 y: over ? top + gap - Double(b.minY) : bottom - gap - Double(b.maxY))
            var placed = b.offsetBy(dx: origin.x, dy: origin.y)
            if e == .overBar || e == .underBar, let ends {
                // Over a very narrow letter (i, l) the bar is a little longer.
                let middle = (ends.lowerBound + ends.upperBound) / 2
                let width = max(ends.upperBound - ends.lowerBound, min(Double(base.width), spacing.shortestBar * points / 100))
                placed = CGRect(x: middle - width / 2, y: Double(b.minY + origin.y), width: width, height: Double(b.height))
                p.addRule(placed)
            } else {
                p.addGlyph(StretchedGlyph(font: mf, construction: cons, origin: origin, bounds: placed))
            }
            if e.stretches { p.addLine(over: over, from: Double(placed.minX), to: Double(placed.maxX)) }
            if over { top = Double(placed.maxY) } else { bottom = Double(placed.minY) }
        }
        let t = spacing.strikeThickness * points / 100
        for e in marks where e.placement == .strike {
            let lo = CGPoint(x: base.minX, y: base.minY), hi = CGPoint(x: base.maxX, y: base.maxY)
            switch e {
            case .strikeThrough:
                p.addStroke(Stroke(from: CGPoint(x: base.minX, y: base.midY), to: CGPoint(x: base.maxX, y: base.midY), width: t))
            case .slashDown:
                p.addStroke(Stroke(from: CGPoint(x: lo.x, y: hi.y), to: CGPoint(x: hi.x, y: lo.y), width: t))
            case .crossOut:
                p.addStroke(Stroke(from: lo, to: hi, width: t))
                p.addStroke(Stroke(from: CGPoint(x: lo.x, y: hi.y), to: CGPoint(x: hi.x, y: lo.y), width: t))
            default: // not, slash up
                p.addStroke(Stroke(from: lo, to: hi, width: t))
            }
        }
    }
}
