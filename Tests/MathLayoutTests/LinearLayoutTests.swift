// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Testing
import MathCore
@testable import MathLayout

private let engine = LinearLayout()
private func row(_ s: String) -> RowLayout { engine.layout(Slot(text: s)) }
private func psName(_ f: CTFont) -> String { CTFontCopyPostScriptName(f) as String }

@Test(.timeLimit(.minutes(1))) func fontsPerStyleFromSpec() {
    let r = row("sinx2+")
    #expect(r.runs.map { psName($0.font) } ==
            ["Times-Roman", "Times-Roman", "Times-Roman", "Times-Italic", "Times-Roman", "Symbol"])
    #expect(r.runs.allSatisfy { CTFontGetSize($0.font) == 12 })
}

@Test(.timeLimit(.minutes(1))) func greekLowerCaseIsSlantedSymbol() {
    let r = row("\u{3B1}")
    #expect(psName(r.runs[0].font) == "Symbol")
    #expect(CTFontGetMatrix(r.runs[0].font).c == FontTable.slant)
}

@Test(.timeLimit(.minutes(1))) func descentIsMaxRunDescent() {
    let times = Double(CTFontGetDescent(CTFontCreateWithName("Times-Italic" as CFString, 12, nil)))
    let symbol = Double(CTFontGetDescent(CTFontCreateWithName("Symbol" as CFString, 12, nil)))
    #expect(symbol != times) // otherwise the test below proves nothing
    #expect(abs(row("xy").descent - times) < 0.01)
    let mixed = row("x+y")
    #expect(abs(mixed.descent - max(times, symbol)) < 0.01)
    #expect(abs(mixed.descent - mixed.runs.map(\.descent).max()!) < 1e-9)
    #expect(abs(mixed.ascent - mixed.runs.map(\.ascent).max()!) < 1e-9)
}

@Test(.timeLimit(.minutes(1))) func widthGrowsMonotonically() {
    let text = "sinx+2y=3"
    var last = -1.0
    for n in 1...text.count {
        let w = row(String(text.prefix(n))).width
        #expect(w > last, "width did not grow at \(n)")
        last = w
    }
}

@Test(.timeLimit(.minutes(1))) func emptySlotHasLineHeightOneCaretAndADottedBox() {
    let r = engine.layout(Slot())
    let points = engine.sizes.points(.full)
    #expect(abs(r.width - engine.spacing.emptySlotWidth * points / 100) < 1e-9)
    #expect(r.caretX == [0])
    #expect(r.ascent > 8 && r.descent > 2)
    let box = try! #require(r.slots[0].emptyBox)
    #expect(box.minX > 0 && Double(box.maxX) < r.width)
    #expect(box.minY == 0 && abs(Double(box.height) - engine.spacing.emptySlotHeight * points / 100) < 1e-9)
}

@Test(.timeLimit(.minutes(1))) func caretPositionsAreAdvanceSums() {
    let r = row("xy2")
    #expect(r.caretX.count == 4)
    #expect(r.caretX[0] == 0)
    for i in 0..<3 {
        #expect(abs(r.caretX[i + 1] - (r.caretX[i] + r.runs[i].advance)) < 1e-9)
        #expect(r.runs[i].x == r.caretX[i])
    }
    #expect(r.caretX[3] == r.width)
}

@Test(.timeLimit(.minutes(1))) func operatorAndFunctionSpacing() {
    let full = 12.0
    let plus = row("x+y")
    // Space on both sides of a binary operator.
    #expect(abs(plus.runs[1].x - (plus.runs[0].advance + Spacing.standard.binary * full / 100)) < 1e-9)
    // No space for a unary sign.
    #expect(row("+y").runs[1].x == row("+y").runs[0].advance)
    // Space between a function name and its argument, none inside the name.
    let sinx = row("sinx")
    let nameWidth = sinx.runs[0...2].map(\.advance).reduce(0, +)
    #expect(abs(sinx.runs[3].x - (nameWidth + Spacing.standard.functionArgument * full / 100)) < 1e-9)
    #expect(abs(sinx.runs[2].x - sinx.runs[0...1].map(\.advance).reduce(0, +)) < 1e-9)
}

@Test(.timeLimit(.minutes(1))) func hitTestPicksNearestGap() {
    let r = row("xyz")
    for i in r.caretX.indices {
        #expect(r.hitTest(x: r.caretX[i]) == i)
        #expect(r.hitTest(x: r.caretX[i] + 0.1) == i)
    }
    // Left and right of the middle of the first glyph.
    let mid = (r.caretX[0] + r.caretX[1]) / 2
    #expect(r.hitTest(x: mid - 0.2) == 0)
    #expect(r.hitTest(x: mid + 0.2) == 1)
    #expect(r.hitTest(x: -50) == 0)
    #expect(r.hitTest(x: 500) == 3)
}

// MARK: Minus (#82)

@Test(.timeLimit(.minutes(1))) func mathStyleHyphenIsDrawnAsAMinusLikePlus() {
    // An equation saved before #82 has a Math-style "-": it is drawn as U+2212, as wide as +,
    // in the Symbol style, with binary spacing.
    let legacy = row("b-4"), minus = row("b\u{2212}4"), plus = row("b+4")
    #expect(psName(legacy.runs[1].font) == psName(plus.runs[1].font))
    #expect(abs(legacy.runs[1].advance - plus.runs[1].advance) < 0.01)
    #expect(abs(legacy.width - minus.width) < 0.01)
    #expect(abs(legacy.width - plus.width) < 0.01)
    // A Text-style hyphen stays a short hyphen.
    let text = engine.layout(Slot(items: [.char(Char("b")), .char(Char("-", style: .text)), .char(Char("4"))]))
    #expect(text.runs[1].advance < plus.runs[1].advance - 1)
}

// MARK: Relation spacing (#87)

@Test(.timeLimit(.minutes(1))) func elementOfGetsTheSameSpaceAsEquals() {
    // ∈ is a relation: the same automatic space as = on each side.
    for rel in ["\u{2208}", "="] {
        let r = row("k\(rel)n")
        // Plus the italics correction of k before the relation (#171).
        let glyphs = r.runs.map(\.advance).reduce(0, +) + engine.italicCorrection(Char("k"), style: .variable, in: .full)
        #expect(abs(r.width - glyphs - 2 * Spacing.standard.relation * 12 / 100) < 0.01, "\(rel)")
    }
}

// #151: sin²x — the exponent sits on the name; the function space goes after the exponent.
@Test(.timeLimit(.minutes(1))) func functionSpaceGoesAfterTheScriptsOfAName() throws {
    let thin = Spacing.standard.functionArgument * 12 / 100
    for kind in [TemplateKind.superscript, .subscript] {
        let slot = Slot(items: Slot(text: "sin").items + [.template(Template(kind, [Slot(text: "2")], in: .full))] + Slot(text: "x").items)
        let r = engine.layout(slot)
        let nameEnd = r.runs[0...2].map(\.advance).reduce(0, +)
        let script = try #require(r.frame(for: SlotPath([.init(item: 3, slot: 0)])))
        #expect(script.origin.x < nameEnd + thin / 2, "\(kind): no gap between sin and its script")
        // x starts at least a thin space after the script.
        #expect(r.runs[3].x - (script.origin.x + script.width) >= thin - 1e-9, "\(kind): space before x")
    }
}

// #152: 2 sin x, θ cos θ — a thin space before a recognized name after an operand.
@Test(.timeLimit(.minutes(1))) func functionNameAfterAnOperandGetsAThinSpace() {
    let thin = Spacing.standard.functionArgument * 12 / 100
    for text in ["2sinx", "ycosx", "\u{3B8}cos\u{3B8}"] {
        let r = row(text)
        #expect(abs(r.runs[1].x - (r.runs[0].advance + thin)) < 1e-9, "\(text)")
    }
    // Not at the start, not doubled after another name or after a binary operator's space.
    #expect(row("sinx").runs[0].x == 0)
    let sincos = row("sincosx")
    #expect(abs(sincos.runs[3].x - (sincos.runs[0...2].map(\.advance).reduce(0, +) + thin)) < 1e-9)
    let plus = row("x+sinx")
    #expect(abs(plus.runs[2].x - (plus.runs[1].x + plus.runs[1].advance + Spacing.standard.binary * 12 / 100)) < 1e-9)
}

// #153: ∪ was drawn from a small fallback glyph (Times has none), ∩ full height.
@Test(.timeLimit(.minutes(1))) func unionAndIntersectionMatchAndAreBinary() {
    let u = row("A\u{222A}B"), n = row("A\u{2229}B")
    let ink = { (r: RowLayout) in CTLineGetBoundsWithOptions(r.runs[1].line, .useGlyphPathBounds) }
    #expect(psName(u.runs[1].font) == "Symbol")
    #expect(abs(ink(u).height - ink(n).height) < 0.2, "∪ \(ink(u)) vs ∩ \(ink(n))")
    #expect(abs(ink(u).maxY - ink(n).maxY) < 0.2)
    // Binary operators, like + (TeX \cup \cap): a space each side.
    let b = Spacing.standard.binary * 12 / 100
    #expect(abs(u.runs[1].x - (u.runs[0].advance + b)) < 1e-9)
    #expect(abs(n.runs[1].x - (n.runs[0].advance + b)) < 1e-9)
}

// #154: U+03D5 (Cmd+G, F; LaTeX \phi) is the stroked phi, U+03C6 (Cmd+G, J; \varphi) the loopy one,
// as in Unicode 3.0 and STIX. The stroke rises above the loop: compare the ink tops with STIX.
@Test(.timeLimit(.minutes(1))) func phiShapesFollowTheCodePoints() {
    let stix = CTFontCreateWithName("STIXTwoMath-Regular" as CFString, 12, nil)
    func top(_ s: String, _ f: CTFont) -> Double {
        Double(CTLineGetBoundsWithOptions(LinearLayout.line(s, f), .useGlyphPathBounds).maxY)
    }
    #expect(top("\u{03D5}", stix) > top("\u{03C6}", stix) + 1, "STIX: U+03D5 is the stroked one")
    for style in [Style.lcGreek, .symbol] {
        let r = engine.layout(Slot(items: [.char(Char("\u{03D5}", style: style)), .char(Char("\u{03C6}", style: style))]))
        let stroked = Double(CTLineGetBoundsWithOptions(r.runs[0].line, .useGlyphPathBounds).maxY)
        let loopy = Double(CTLineGetBoundsWithOptions(r.runs[1].line, .useGlyphPathBounds).maxY)
        #expect(stroked > loopy + 1, "\(style): U+03D5 top \(stroked), U+03C6 top \(loopy)")
    }
}
