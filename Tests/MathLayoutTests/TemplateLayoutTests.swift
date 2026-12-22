// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Testing
import MathCore
@testable import MathLayout

private let engine = LinearLayout()
private let c12 = engine.mathFont(.full).constants
private func path(_ steps: (Int, Int)...) -> SlotPath { SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }) }
private func tpl(_ k: TemplateKind, _ slots: Slot..., in size: SizeRole = .full) -> Item {
    .template(Template(k, slots, in: size))
}
private func eq(_ items: Item...) -> Equation { Equation(root: Slot(items: items)) }
private func chars(_ s: String) -> [Item] { Slot(text: s).items }
private func close(_ a: Double, _ b: Double, _ tol: Double = 0.01) -> Bool { abs(a - b) <= tol }

@Test(.timeLimit(.minutes(1))) func fractionBarIsCenteredOnTheMathAxis() throws {
    let r = engine.layout(eq(tpl(.fraction, Slot(text: "1"), Slot(text: "22"))))
    let bar = try #require(r.rules.first).rect
    #expect(close(Double(bar.midY), c12.axisHeight))
    #expect(close(Double(bar.height), c12.fractionRuleThickness))
    let num = try #require(r.frame(for: path((0, 0)))), den = try #require(r.frame(for: path((0, 1))))
    // Numerator and denominator centered on the bar; bar overhangs the wider one.
    #expect(close(num.origin.x + num.width / 2, Double(bar.midX)))
    #expect(close(den.origin.x + den.width / 2, Double(bar.midX)))
    #expect(close(Double(bar.width), den.width + 2 * engine.spacing.fractionBarOverhang * 12 / 100))
    // Display-style shifts at Full size are the minimum.
    #expect(num.origin.y >= c12.fractionNumeratorDisplayStyleShiftUp - 1e-9)
    #expect(-den.origin.y >= c12.fractionDenominatorDisplayStyleShiftDown - 1e-9)
    // And the ink keeps the display-style gap to the bar.
    let numInk = r.runs.filter { $0.y > 0 }.map { Double(CTLineGetBoundsWithOptions($0.line, .useGlyphPathBounds).minY) + $0.y }.min()!
    #expect(numInk - Double(bar.maxY) >= c12.fractionNumDisplayStyleGapMin - 1e-9)
}

@Test(.timeLimit(.minutes(1))) func reducedFractionIsOneSizeSmallerWithTextStyleShifts() throws {
    let r = engine.layout(eq(tpl(.reducedFraction, Slot(text: "1"), Slot(text: "2"))))
    #expect(r.runs.allSatisfy { close(Double(CTFontGetSize($0.font)), 6.96) })
    let num = try #require(r.frame(for: path((0, 0))))
    #expect(num.origin.y >= c12.fractionNumeratorShiftUp - 1e-9)
    #expect(num.origin.y < c12.fractionNumeratorDisplayStyleShiftUp)
}

@Test(.timeLimit(.minutes(1))) func superscriptIsRaisedByTheMathConstant() throws {
    let r = engine.layout(eq(chars("x")[0], tpl(.superscript, Slot(text: "2"))))
    let sup = try #require(r.frame(for: path((1, 0))))
    #expect(close(sup.origin.y, c12.superscriptShiftUp))
    #expect(sup.size == .sub)
    #expect(close(Double(CTFontGetSize(r.runs[1].font)), 6.96))
    // It starts after the base plus the italics correction of x (#87) and adds the space after a script.
    let ic = engine.italicCorrection(Char("x"), style: .variable, in: .full)
    #expect(ic > 0)
    #expect(close(sup.origin.x, r.runs[0].advance + ic))
    #expect(close(r.width, r.runs[0].advance + ic + r.runs[1].advance + c12.spaceAfterScript))
}

@Test(.timeLimit(.minutes(1))) func superscriptAfterAnItalicLetterTakesTheItalicsCorrection() throws {
    // #87: k², i², f² sat on the base. The superscript moves right by the MATH table italics
    // correction of the math-italic letter, or by the drawn glyph's overhang if larger.
    let mf = MathFontCache.font(size: 12)
    for letter in ["k", "i", "f"] as [Unicode.Scalar] {
        let r = engine.layout(eq(.char(Char(letter)), tpl(.superscript, Slot(text: "2"))))
        let sup = try #require(r.frame(for: path((1, 0))))
        let table = mf.italicsCorrection(for: try #require(mf.glyph(for: Character(LinearLayout.mathItalic(letter)!))))
        #expect(table > 0, "\(letter)")
        #expect(sup.origin.x >= r.runs[0].advance + table - 1e-9, "\(letter)")
        let ink = CTLineGetBoundsWithOptions(r.runs[0].line, .useGlyphPathBounds)
        #expect(sup.origin.x >= Double(ink.maxX) - 1e-9, "\(letter): the superscript starts past the base ink")
    }
    // An upright base (a number) and a subscript get none.
    let n = engine.layout(eq(chars("2")[0], tpl(.superscript, Slot(text: "2"))))
    #expect(close(try #require(n.frame(for: path((1, 0)))).origin.x, n.runs[0].advance))
    let s = engine.layout(eq(chars("k")[0], tpl(.subscript, Slot(text: "2"))))
    #expect(close(try #require(s.frame(for: path((1, 0)))).origin.x, s.runs[0].advance))
}

@Test(.timeLimit(.minutes(1))) func superscriptOnATallBaseRisesWithTheBase() throws {
    // The base ink top minus superscriptBaselineDropMax wins over the plain shift.
    let r = engine.layout(eq(tpl(.fraction, Slot(text: "1"), Slot(text: "2")), tpl(.superscript, Slot(text: "2"))))
    let sup = try #require(r.frame(for: path((1, 0))))
    let baseTop = r.rules[0].rect.maxY + 8 // numerator ink is far above the bar
    #expect(sup.origin.y > c12.superscriptShiftUp)
    #expect(sup.origin.y >= Double(baseTop) - c12.superscriptBaselineDropMax - 8)
}

@Test(.timeLimit(.minutes(1))) func subscriptIsLoweredByTheMathConstant() throws {
    let r = engine.layout(eq(chars("x")[0], tpl(.subscript, Slot(text: "i"))))
    let sub = try #require(r.frame(for: path((1, 0))))
    #expect(close(-sub.origin.y, c12.subscriptShiftDown))
}

@Test(.timeLimit(.minutes(1))) func subAndSuperscriptKeepTheirGap() throws {
    let r = engine.layout(eq(chars("x")[0], tpl(.subSuperscript, Slot(text: "i"), Slot(text: "2"))))
    let sub = try #require(r.frame(for: path((1, 0)))), sup = try #require(r.frame(for: path((1, 1))))
    #expect(sup.origin.y >= c12.superscriptShiftUp - 1e-9)
    #expect(-sub.origin.y >= c12.subscriptShiftDown - 1e-9)
    let subInkTop = Double(CTLineGetBoundsWithOptions(r.runs[1].line, .useGlyphPathBounds).maxY) + sub.origin.y
    let supInkBottom = Double(CTLineGetBoundsWithOptions(r.runs[2].line, .useGlyphPathBounds).minY) + sup.origin.y
    #expect(supInkBottom - subInkTop >= c12.subSuperscriptGapMin - 1e-9)
    // The superscript is right of the subscript by the italics correction of x (#87).
    #expect(close(sup.origin.x - sub.origin.x, engine.italicCorrection(Char("x"), style: .variable, in: .full)))
}

@Test(.timeLimit(.minutes(1))) func nestedScriptsGoDownToSubSubAndStop() {
    let inner = Template(.superscript, [Slot(text: "z")], in: .sub)
    let mid = Template(.superscript, [Slot(items: chars("y") + [.template(inner)])], in: .full)
    let r = engine.layout(eq(chars("x")[0], .template(mid)))
    #expect(r.runs.map { CTFontGetSize($0.font) } == [12, 6.96, 5.04])
}

@Test(.timeLimit(.minutes(1))) func squareRootCoversTheRadicand() throws {
    for radicand in [Slot(text: "y"), Slot(items: [tpl(.fraction, Slot(text: "a"), Slot(text: "b"))])] {
        let r = engine.layout(eq(tpl(.squareRoot, radicand)))
        let sign = try #require(r.glyphs.first).bounds
        let bar = try #require(r.rules.first).rect // the overbar comes before the radicand's rules
        let rad = try #require(r.frame(for: path((0, 0))))
        // Ink of the radicand: everything except the sign and the overbar.
        var ink = CGRect.null
        for run in r.runs { ink = ink.union(CTLineGetBoundsWithOptions(run.line, .useGlyphPathBounds).offsetBy(dx: run.x, dy: run.y)) }
        for rule in r.rules.dropFirst() { ink = ink.union(rule.rect) }
        let gap = c12.radicalDisplayStyleVerticalGap
        #expect(Double(bar.minY) >= Double(ink.maxY) + gap - 1e-6, "bar above the radicand by the gap")
        #expect(close(Double(bar.height), c12.radicalRuleThickness))
        #expect(sign.minY <= ink.minY + 0.01, "sign reaches below the radicand")
        #expect(abs(sign.maxY - bar.maxY) < 0.01, "sign top meets the bar top")
        #expect(bar.minX <= sign.maxX && Double(bar.maxX) >= rad.origin.x + rad.width, "bar spans the radicand")
        #expect(Double(sign.maxX) <= rad.origin.x, "radicand right of the sign")
    }
    // A fraction radicand needs a taller sign than y.
    let small = engine.layout(eq(tpl(.squareRoot, Slot(text: "y")))).glyphs[0].bounds.height
    let tall = engine.layout(eq(tpl(.squareRoot, Slot(items: [tpl(.fraction, Slot(text: "a"), Slot(text: "b"))])))).glyphs[0].bounds.height
    #expect(tall > small * 1.5)
}

@Test(.timeLimit(.minutes(1))) func nthRootIndexSitsLeftAndAboveAtSubSize() throws {
    let r = engine.layout(eq(tpl(.nthRoot, Slot(text: "x"), Slot(text: "3"))))
    let sign = try #require(r.glyphs.first).bounds
    let index = try #require(r.frame(for: path((0, 1))))
    #expect(index.size == .sub)
    #expect(index.origin.x < Double(sign.midX))
    #expect(index.origin.y > Double(sign.minY) + 0.3 * Double(sign.height))
}

@Test(.timeLimit(.minutes(1))) func fencesStretchAroundTheContentAndCenterOnTheAxis() throws {
    let plain = engine.layout(eq(tpl(.parentheses, Slot(text: "x"))))
    let tall = engine.layout(eq(tpl(.parentheses, Slot(items: [tpl(.fraction, Slot(text: "a"), Slot(text: "b"))]))))
    #expect(tall.glyphs.count == 2)
    let content = try #require(tall.frame(for: path((0, 0))))
    var ink = CGRect.null
    for run in tall.runs { ink = ink.union(CTLineGetBoundsWithOptions(run.line, .useGlyphPathBounds).offsetBy(dx: run.x, dy: run.y)) }
    for g in tall.glyphs {
        #expect(g.bounds.minY <= ink.minY && g.bounds.maxY >= ink.maxY, "fence covers the fraction")
        #expect(close(Double(g.bounds.midY), c12.axisHeight))
    }
    #expect(tall.glyphs[0].bounds.maxX <= content.origin.x)
    #expect(Double(tall.glyphs[1].bounds.minX) >= content.origin.x + content.width)
    #expect(tall.glyphs[0].bounds.height > plain.glyphs[0].bounds.height * 1.5)
    for k in [TemplateKind.brackets, .braces, .absoluteValue] {
        let r = engine.layout(eq(tpl(k, Slot(items: [tpl(.fraction, Slot(text: "a"), Slot(text: "b"))]))))
        #expect(r.glyphs.count == 2, "\(k)")
        #expect(r.glyphs[0].bounds.height > plain.glyphs[0].bounds.height * 1.5, "\(k) stretches")
    }
}

@Test(.timeLimit(.minutes(1))) func slashAndDiagonalFractions() throws {
    let slash = engine.layout(eq(tpl(.slashFraction, Slot(text: "a"), Slot(text: "b"))))
    #expect(slash.runs.count == 3)
    #expect(slash.runs.allSatisfy { $0.y == 0 }, "slash fraction stays on the baseline")
    let diag = engine.layout(eq(tpl(.diagonalFraction, Slot(text: "1"), Slot(text: "2"))))
    let num = try #require(diag.frame(for: path((0, 0)))), den = try #require(diag.frame(for: path((0, 1))))
    #expect(num.origin.y > 0 && den.origin.y < 0)
    #expect(den.origin.x > num.origin.x + num.width)
    #expect(diag.strokes.count == 1)
}

@Test(.timeLimit(.minutes(1))) func slotFramesAreInTabOrderAndHitTestFindsTheInnermostSlot() throws {
    let e = eq(chars("x")[0], tpl(.superscript, Slot(text: "2")), chars("+")[0],
               tpl(.fraction, Slot(text: "1"), Slot(items: [tpl(.squareRoot, Slot(text: "y"))])))
    let r = engine.layout(e)
    #expect(r.slots.map(\.path) == e.slotPaths)
    for f in r.slots {
        let mid = CGPoint(x: f.caretX.last! - 0.2, y: f.origin.y + 1) // caretX is absolute
        #expect(r.hitTest(mid).path == f.path, "\(f.path)")
        #expect(r.hitTest(mid).index == f.caretX.count - 1)
    }
    // Far outside: the nearest slot, here the root end.
    #expect(r.hitTest(CGPoint(x: 1000, y: 0)) == Cursor(path: .root, index: 4))
}

@Test(.timeLimit(.minutes(1))) func emptySlotsHaveDottedBoxesAndTheTemplateStillLaysOut() throws {
    let r = engine.layout(eq(tpl(.fraction, Slot(), Slot())))
    let boxes = r.slots.compactMap(\.emptyBox)
    #expect(boxes.count == 2)
    #expect(boxes[0].minY > r.rules[0].rect.maxY && boxes[1].maxY < r.rules[0].rect.minY)
    #expect(r.slots[0].emptyBox == nil)
}

@Test(.timeLimit(.minutes(1))) func rowBoxHoldsEveryNestedPart() {
    let e = eq(tpl(.parentheses, Slot(items: [tpl(.fraction, Slot(items: [tpl(.squareRoot, Slot(text: "x"))]),
                                                  Slot(items: chars("y") + [tpl(.subscript, Slot(text: "j"))]))])))
    let r = engine.layout(e)
    for f in r.slots {
        #expect(r.descent >= f.descent - f.origin.y - 1e-9)
        #expect(r.ascent >= f.ascent + f.origin.y - 1e-9)
    }
    for g in r.glyphs { #expect(r.descent >= -Double(g.bounds.minY) - 1e-9) }
    #expect(r.descent >= -Double(r.inkBounds.minY) - 1e-9)
}

// #119: f(x) — the italic f's hook ran into the "(".
private func runInk(_ r: GlyphRun) -> CGRect {
    CTLineGetBoundsWithOptions(r.line, .useGlyphPathBounds).offsetBy(dx: r.x, dy: r.y)
}

@Test(.timeLimit(.minutes(1))) func italicLetterStaysClearOfAFollowingOpenFence() throws {
    for letter in ["f", "x", "a", "z", "\u{3BE}"] as [Unicode.Scalar] {
        // A typed "(" character.
        let r = engine.layout(Equation(root: Slot(items: [.char(Char(letter))] + chars("(x)"))))
        let gap = Double(runInk(r.runs[1]).minX - runInk(r.runs[0]).maxX)
        #expect(gap > 0.1, "\(letter)( gap \(gap)")
        // A parentheses template (Cmd+9).
        let t = engine.layout(eq(.char(Char(letter)), tpl(.parentheses, Slot(text: "x"))))
        let open = try #require(t.glyphs.first)
        let tgap = Double(open.bounds.minX - runInk(t.runs[0]).maxX)
        #expect(tgap > 0.1, "\(letter)(▫) gap \(tgap)")
    }
    // An upright letter and a letter before a non-fence get no extra space.
    let n = engine.layout(Equation(root: Slot(items: chars("2(x)"))))
    #expect(close(n.runs[1].x, n.runs[0].advance))
    let fx = engine.layout(Equation(root: Slot(items: chars("fx"))))
    #expect(close(fx.runs[1].x, fx.runs[0].advance))
}

// #171: δ= was tighter than =x (the slanted δ leans into the relation space), and the tail of
// f ran into the bar in |f(x)|.
@Test(.timeLimit(.minutes(1))) func italicLetterTakesItsCorrectionBeforeARelation() {
    let rel = Spacing.standard.relation * 12 / 100
    for (letter, relation) in [("\u{3B4}", "="), ("\u{3B4}", "\u{21D2}"), ("\u{3B4}", ">"), ("f", "=")] as [(Unicode.Scalar, Unicode.Scalar)] {
        let r = engine.layout(Slot(items: [.char(Char(letter)), .char(Char(relation)), .char(Char("x"))]))
        let ic = engine.italicCorrection(Char(letter), style: r.runs[0].style, in: .full)
        #expect(ic > 0, "\(letter)")
        #expect(abs(r.runs[1].x - (r.runs[0].advance + ic + rel)) < 1e-9, "\(letter)\(relation)")
        // The ink gap on the left is at least the relation space, like the ink gap on the right.
        let leftGap = Double(runInk(r.runs[1]).minX - runInk(r.runs[0]).maxX)
        #expect(leftGap >= rel - 0.3, "\(letter)\(relation): left ink gap \(leftGap)")
    }
}

@Test(.timeLimit(.minutes(1))) func italicTailStaysClearOfABarOnItsLeft() throws {
    // Absolute value template |f|.
    let t = engine.layout(eq(tpl(.absoluteValue, Slot(text: "f"))))
    let bars = t.glyphs.sorted { $0.bounds.minX < $1.bounds.minX }
    let f = runInk(t.runs[0])
    #expect(Double(f.minX - bars[0].bounds.maxX) > 0.3, "left bar to f \(f.minX - bars[0].bounds.maxX)")
    #expect(Double(bars[1].bounds.minX - f.maxX) > 0.3, "f to right bar \(bars[1].bounds.minX - f.maxX)")
    // A typed bar character, and an open fence character, before f.
    for open in ["|", "("] {
        let r = engine.layout(Slot(items: Slot(text: open).items + [.char(Char("f"))]))
        #expect(Double(runInk(r.runs[1]).minX - runInk(r.runs[0]).maxX) > 0.3, "\(open)f")
    }
}
