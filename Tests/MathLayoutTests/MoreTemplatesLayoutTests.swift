// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Testing
import MathCore
@testable import MathLayout

// The last palette templates (#69): bra-ket, reduced diagonal fraction, long division,
// left scripts, generic big operator.

private let engine = LinearLayout()
private let c12 = engine.mathFont(.full).constants
private func path(_ steps: (Int, Int)...) -> SlotPath { SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }) }
private func tpl(_ k: TemplateKind, _ slots: Slot...) -> Item { .template(Template(k, slots, in: .full)) }
private func eq(_ items: Item...) -> Equation { Equation(root: Slot(items: items)) }
private func close(_ a: Double, _ b: Double, _ tol: Double = 0.01) -> Bool { abs(a - b) <= tol }

@Test(.timeLimit(.minutes(1))) func braKetHasThreeStretchedFencesAroundBothSlots() throws {
    let r = engine.layout(eq(tpl(.braKet, Slot(text: "a"), Slot(text: "b"))))
    #expect(r.glyphs.count == 3, "⟨ | ⟩")
    let bra = try #require(r.frame(for: path((0, 0)))), ket = try #require(r.frame(for: path((0, 1))))
    let xs = r.glyphs.map { Double($0.bounds.midX) }
    #expect(xs[0] < bra.origin.x && bra.origin.x + bra.width < xs[1] && xs[1] < ket.origin.x)
    #expect(ket.origin.x + ket.width < xs[2])
    for g in r.glyphs { #expect(close(Double(g.bounds.midY), c12.axisHeight)) }
    // A tall ket makes all three fences tall.
    let tall = engine.layout(eq(tpl(.braKet, Slot(text: "a"), Slot(items: [tpl(.fraction, Slot(text: "1"), Slot(text: "2"))]))))
    for g in tall.glyphs { #expect(g.bounds.height > 20) }
}

@Test(.timeLimit(.minutes(1))) func reducedDiagonalFractionIsSmallerThanTheFullOne() throws {
    let full = engine.layout(eq(tpl(.diagonalFraction, Slot(text: "1"), Slot(text: "2"))))
    let reduced = engine.layout(eq(tpl(.reducedDiagonalFraction, Slot(text: "1"), Slot(text: "2"))))
    #expect(reduced.frame(for: path((0, 0)))?.size == .sub)
    #expect(reduced.strokes.count == 1)
    #expect(reduced.width < full.width)
}

@Test(.timeLimit(.minutes(1))) func longDivisionBarsTheDividendAndPutsTheQuotientOverIt() throws {
    let r = engine.layout(eq(.char(Char("3")), tpl(.longDivisionWithQuotient, Slot(text: "126"), Slot(text: "42"))))
    let sign = try #require(r.glyphs.first)
    let bar = try #require(r.rules.first).rect
    let dividend = try #require(r.frame(for: path((1, 0)))), quotient = try #require(r.frame(for: path((1, 1))))
    // The sign is left of the dividend and reaches the bar; the bar covers the dividend.
    #expect(Double(sign.bounds.maxX) <= dividend.origin.x)
    #expect(close(Double(sign.bounds.maxY), Double(bar.maxY), 0.05))
    #expect(Double(bar.minX) <= dividend.origin.x && Double(bar.maxX) >= dividend.origin.x + dividend.width)
    #expect(dividend.origin.y == 0)
    // The quotient sits over the bar, starting with the dividend.
    #expect(quotient.origin.y > Double(bar.maxY))
    let digits = r.runs.filter { abs($0.y - quotient.origin.y) < 0.001 }
    #expect(digits.count == 2, "4 and 2 on the quotient baseline")
    #expect(close(quotient.origin.x, dividend.origin.x))
    // Without a quotient: one slot.
    let plain = engine.layout(eq(tpl(.longDivision, Slot(text: "126"))))
    #expect(plain.slots.count == 2 && plain.rules.count == 1)
}

@Test(.timeLimit(.minutes(1))) func leftScriptsSitBeforeTheBaseOnTheRight() throws {
    // ¹⁴₆C
    let r = engine.layout(eq(tpl(.leftSubSuperscript, Slot(text: "6"), Slot(text: "14")), .char(Char("C"))))
    let sub = try #require(r.frame(for: path((0, 0)))), sup = try #require(r.frame(for: path((0, 1))))
    #expect(sub.size == .sub && sup.size == .sub)
    let base = try #require(r.runs.first { $0.y == 0 && $0.style != .number })
    // Right aligned: both end at the same x, just before the base.
    #expect(close(sub.origin.x + sub.width, sup.origin.x + sup.width))
    #expect(sup.origin.x + sup.width <= base.x)
    #expect(sup.origin.y > 0 && sub.origin.y < 0)
    // Same shifts as right-hand scripts on the same base.
    let right = engine.layout(eq(.char(Char("C")), tpl(.subSuperscript, Slot(text: "6"), Slot(text: "14"))))
    #expect(close(sup.origin.y, try #require(right.frame(for: path((1, 1)))).origin.y))
    #expect(close(sub.origin.y, try #require(right.frame(for: path((1, 0)))).origin.y))
    // A taller base raises the superscript.
    let tall = engine.layout(eq(tpl(.leftSuperscript, Slot(text: "2")), tpl(.fraction, Slot(text: "a"), Slot(text: "b"))))
    #expect(try #require(tall.frame(for: path((0, 0)))).origin.y > sup.origin.y)
}

@Test(.timeLimit(.minutes(1))) func genericBigOperatorCentersItsSlotOnTheAxisAndPlacesLimits() throws {
    let op = Slot(text: "\u{2211}", size: .symbol)
    let under = engine.layout(eq(tpl(.largeOperator(.overUnder), op, Slot(text: "i"), Slot(text: "n")), .char(Char("x"))))
    let o = try #require(under.frame(for: path((0, 0)))), lower = try #require(under.frame(for: path((0, 1))))
    let upper = try #require(under.frame(for: path((0, 2))))
    #expect(o.size == .symbol && lower.size == .sub && upper.size == .sub)
    #expect(close(o.origin.x + o.width / 2, lower.origin.x + lower.width / 2))
    #expect(upper.origin.y > o.origin.y && lower.origin.y < o.origin.y)
    let glyph = try #require(under.runs.first { close($0.x, o.caretX[0]) })
    #expect(CTFontGetSize(glyph.font) == 18, "Symbol size")
    let scripts = engine.layout(eq(tpl(.largeOperator(.sup), op, Slot(text: "n"))))
    let s = try #require(scripts.frame(for: path((0, 1))))
    #expect(s.origin.x >= (try #require(scripts.frame(for: path((0, 0))))).width - 0.01)
    #expect(s.origin.y > 0)
    // The operand after the template keeps the operator gap.
    let x = try #require(under.frame(for: .root)).caretX[1]
    #expect(x >= max(lower.origin.x + lower.width, upper.origin.x + upper.width, o.origin.x + o.width)
        + engine.spacing.bigOperatorGap * 12 / 100 - 0.01)
}
