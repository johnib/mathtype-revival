// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Foundation
import MathCore

/// Layouts for the last palette templates (#69): left scripts, long division, bra-ket and
/// the generic big operator. The reduced diagonal fraction uses the diagonal fraction layout.
extension LinearLayout {
    /// The layout of one of these templates, or nil for other kinds.
    /// `nextInk` is the ink of the item on the right (the base of left scripts).
    func layoutMore(_ t: Template, _ slots: [Piece], slotSize: SizeRole, nextInk: CGRect) -> Piece? {
        switch t.kind {
        case .leftSuperscript: return leftScripts(sup: slots[0], sub: nil, slotSize: slotSize, baseInk: nextInk)
        case .leftSubscript: return leftScripts(sup: nil, sub: slots[0], slotSize: slotSize, baseInk: nextInk)
        case .leftSubSuperscript: return leftScripts(sup: slots[1], sub: slots[0], slotSize: slotSize, baseInk: nextInk)
        case .longDivision: return longDivision(slots[0], quotient: nil, slotSize: slotSize)
        case .longDivisionWithQuotient: return longDivision(slots[0], quotient: slots[1], slotSize: slotSize)
        case .braKet: return braKet(slots[0], slots[1], slotSize: slotSize)
        case .largeOperator(let l): return largeOperator(l, slots, slotSize: slotSize)
        default: return nil
        }
    }

    // MARK: Left scripts

    /// Scripts before the base, right aligned so they touch it; the shifts are the
    /// right-hand script shifts for the base on the right.
    private func leftScripts(sup: Piece?, sub: Piece?, slotSize: SizeRole, baseInk: CGRect) -> Piece {
        let c = constants(slotSize)
        let (u, v) = scriptShifts(sup: sup, sub: sub, c: c, baseInk: baseInk)
        let w = max(sup?.width ?? 0, sub?.width ?? 0)
        let lead = c.spaceAfterScript
        var p = Piece()
        if var s = sup { s.translate(dx: lead + w - s.width, dy: u); p.merge(s) }
        if var s = sub { s.translate(dx: lead + w - s.width, dy: -v); p.merge(s) }
        p.width = lead + w
        return p
    }

    // MARK: Long division

    /// The dividend under a bar, with a stretched ")" on the left; the quotient sits over the bar.
    private func longDivision(_ dividend: Piece, quotient: Piece?, slotSize: SizeRole) -> Piece {
        var dividend = dividend
        let points = sizes.points(slotSize)
        let mf = mathFont(slotSize)
        let c = constants(slotSize)
        let cap = Double(CTFontGetCapHeight(fonts.font(for: .text, points: points)))
        let ink = dividend.ink.isNull ? CGRect(x: 0, y: 0, width: dividend.width, height: cap) : dividend.ink
        let rule = c.radicalRuleThickness
        let gap = c.radicalVerticalGap
        let top = max(Double(ink.maxY), cap) + gap
        let bottom = min(Double(ink.minY), 0) - gap / 2
        // The sign: the smallest ")" variant that reaches from the bottom to the bar.
        let g = mf.glyph(for: ")") ?? 0
        let cons = mf.verticalVariant(for: g, minHeight: top + rule - bottom)
        let b = mf.bounds(of: cons)
        let origin = CGPoint(x: -Double(b.minX), y: top + rule - Double(b.maxY))
        let placed = b.offsetBy(dx: origin.x, dy: origin.y)
        var p = Piece()
        p.addGlyph(StretchedGlyph(font: mf, construction: cons, origin: origin, bounds: placed))
        let hgap = spacing.radicalHorizontalGap * points / 100
        let x = Double(placed.maxX) + hgap
        dividend.translate(dx: x, dy: 0)
        let end = x + dividend.width + hgap
        // The bar starts at the top of the sign.
        p.addRule(CGRect(x: Double(placed.minX), y: top, width: end - Double(placed.minX), height: rule))
        p.merge(dividend)
        p.width = end
        if var q = quotient {
            let qBottom = q.ink.isNull ? -q.descent : min(Double(q.ink.minY), 0)
            q.translate(dx: x, dy: top + rule + gap - qBottom)
            p.merge(q)
            p.width = max(p.width, x + q.width)
        }
        return p
    }

    // MARK: Bra-ket

    /// ⟨bra|ket⟩: the angle brackets and the middle bar stretch over both slots,
    /// centered on the math axis like the other fences.
    private func braKet(_ bra: Piece, _ ket: Piece, slotSize: SizeRole) -> Piece {
        var bra = bra, ket = ket
        let points = sizes.points(slotSize)
        let mf = mathFont(slotSize)
        let axis = mf.constants.axisHeight
        let over = spacing.fenceOverhang * points / 100
        let ink = bra.ink.union(ket.ink)
        let half = (ink.isNull ? 0 : max(Double(ink.maxY) - axis, axis - Double(ink.minY))) + over
        var p = Piece()
        func place(_ s: Character, at x: Double) -> Double {
            let g = mf.glyph(for: s) ?? 0
            let cons = mf.verticalVariant(for: g, minHeight: 2 * half)
            let b = mf.bounds(of: cons)
            var first = cons.glyphs.first?.glyph ?? g
            let advance = Double(CTFontGetAdvancesForGlyphs(mf.ctFont, .horizontal, &first, nil, 1))
            let origin = CGPoint(x: x, y: axis - Double(b.midY))
            let placed = b.offsetBy(dx: origin.x, dy: origin.y)
            p.addGlyph(StretchedGlyph(font: mf, construction: cons, origin: origin, bounds: placed))
            return max(advance, Double(placed.maxX) - x)
        }
        let gap = spacing.fenceGap * points / 100
        /// Puts a slot at `x`, and gives where it ends. Italic ink that leaves the slot (f) keeps the gap too, as in a fence (#587).
        func put(_ slot: inout Piece, at x: Double) -> Double {
            let left = slot.ink.isNull ? 0 : max(0, -Double(slot.ink.minX))
            let right = slot.ink.isNull ? 0 : max(0, Double(slot.ink.maxX) - slot.width)
            slot.translate(dx: x + left, dy: 0)
            return x + left + slot.width + right
        }
        var x = place("\u{27E8}", at: 0) + gap
        x = put(&bra, at: x) + gap
        x += place("|", at: x) + gap
        x = put(&ket, at: x) + gap
        x += place("\u{27E9}", at: x)
        p.width = x
        p.merge(bra)
        p.merge(ket)
        return p
    }

    // MARK: Generic big operator

    /// The operator slot (at the Symbol size) with its ink centered on the math axis, like the
    /// fixed big operators; limits over / under it or at the script positions. The operand is
    /// the next item, after the big operator gap.
    private func largeOperator(_ l: OperatorLimits, _ slots: [Piece], slotSize: SizeRole) -> Piece {
        let points = sizes.points(slotSize)
        let c = constants(slotSize)
        var op = slots[0]
        if !op.ink.isNull { op.translate(dx: 0, dy: c.axisHeight - Double(op.ink.midY)) }
        let lower: Piece? = l.hasLower ? slots[1] : nil
        let upper: Piece? = l.hasUpper ? slots[l.hasLower ? 2 : 1] : nil
        var p: Piece
        if l.isOverUnder {
            let placement: ScriptPlacement = l == .over ? .over : (l == .under ? .under : .overUnder)
            p = limit(placement, [op] + [lower, upper].compactMap { $0 }, slotSize: slotSize)
        } else {
            p = Piece()
            let opInk = op.ink.isNull ? CGRect(x: 0, y: 0, width: op.width, height: 0) : op.ink
            let (u, v) = scriptShifts(sup: upper, sub: lower, c: c, baseInk: opInk)
            var end = op.width
            if var s = upper { s.translate(dx: op.width, dy: u); end = max(end, op.width + s.width); p.merge(s) }
            if var s = lower { s.translate(dx: op.width, dy: -v); end = max(end, op.width + s.width); p.merge(s) }
            p.merge(op)
            p.width = end + c.spaceAfterScript
        }
        p.width += spacing.bigOperatorGap * points / 100
        return p
    }
}
