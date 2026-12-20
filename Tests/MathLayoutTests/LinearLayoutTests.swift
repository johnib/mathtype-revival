import CoreText
import Testing
import MathCore
@testable import MathLayout

private let engine = LinearLayout()
private func row(_ s: String) -> RowLayout { engine.layout(Slot(text: s)) }
private func psName(_ f: CTFont) -> String { CTFontCopyPostScriptName(f) as String }

@Test func fontsPerStyleFromSpec() {
    let r = row("sinx2+")
    #expect(r.runs.map { psName($0.font) } ==
            ["Times-Roman", "Times-Roman", "Times-Roman", "Times-Italic", "Times-Roman", "Symbol"])
    #expect(r.runs.allSatisfy { CTFontGetSize($0.font) == 12 })
}

@Test func greekLowerCaseIsSlantedSymbol() {
    let r = row("\u{3B1}")
    #expect(psName(r.runs[0].font) == "Symbol")
    #expect(CTFontGetMatrix(r.runs[0].font).c == FontTable.slant)
}

@Test func descentIsMaxRunDescent() {
    let times = Double(CTFontGetDescent(CTFontCreateWithName("Times-Italic" as CFString, 12, nil)))
    let symbol = Double(CTFontGetDescent(CTFontCreateWithName("Symbol" as CFString, 12, nil)))
    #expect(symbol != times) // otherwise the test below proves nothing
    #expect(abs(row("xy").descent - times) < 0.01)
    let mixed = row("x+y")
    #expect(abs(mixed.descent - max(times, symbol)) < 0.01)
    #expect(abs(mixed.descent - mixed.runs.map(\.descent).max()!) < 1e-9)
    #expect(abs(mixed.ascent - mixed.runs.map(\.ascent).max()!) < 1e-9)
}

@Test func widthGrowsMonotonically() {
    let text = "sinx+2y=3"
    var last = -1.0
    for n in 1...text.count {
        let w = row(String(text.prefix(n))).width
        #expect(w > last, "width did not grow at \(n)")
        last = w
    }
}

@Test func emptySlotHasLineHeightOneCaretAndADottedBox() {
    let r = engine.layout(Slot())
    let points = engine.sizes.points(.full)
    #expect(abs(r.width - engine.spacing.emptySlotWidth * points / 100) < 1e-9)
    #expect(r.caretX == [0])
    #expect(r.ascent > 8 && r.descent > 2)
    let box = try! #require(r.slots[0].emptyBox)
    #expect(box.minX > 0 && Double(box.maxX) < r.width)
    #expect(box.minY == 0 && abs(Double(box.height) - engine.spacing.emptySlotHeight * points / 100) < 1e-9)
}

@Test func caretPositionsAreAdvanceSums() {
    let r = row("xy2")
    #expect(r.caretX.count == 4)
    #expect(r.caretX[0] == 0)
    for i in 0..<3 {
        #expect(abs(r.caretX[i + 1] - (r.caretX[i] + r.runs[i].advance)) < 1e-9)
        #expect(r.runs[i].x == r.caretX[i])
    }
    #expect(r.caretX[3] == r.width)
}

@Test func operatorAndFunctionSpacing() {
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

@Test func hitTestPicksNearestGap() {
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

@Test func mathStyleHyphenIsDrawnAsAMinusLikePlus() {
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

@Test func relationsGetAThickSpaceEachSide() {
    // "In full-size slots, MathType uses thick spaces around relational operators" and a thick
    // space is "a third of an em" (MathType 5 Mac manual p.103, p.37): ∈ like =.
    for rel in ["\u{2208}", "="] {
        let r = row("k\(rel)n")
        let glyphs = r.runs.map(\.advance).reduce(0, +)
        #expect(abs(r.width - glyphs - 2 * 12.0 / 3) < 0.01, "\(rel)")
    }
}
