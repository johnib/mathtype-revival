import Testing
import MathCore
@testable import MathExport

// #164: Align At = / . and Align At Top / Bottom survive LaTeX, Pages LaTeX and MathML.

private func eq(_ t: Template) -> Equation { Equation(root: Slot(items: [.template(t)])) }
private let pile = Template(.pile, [Slot(text: "a=b"), Slot(text: "cc<d"), Slot(text: "e")], alignments: [.equals])

@Test func latexPileAlignedAtEqualsIsASplitColumn() {
    #expect(LaTeXWriter.latex(eq(pile)) == "\\begin{array}{r@{}l}a&{}=b\\\\cc&{}<d\\\\e&\\end{array}")
}

@Test func latexMatrixAlignedAtDecimalAndTop() {
    let m = Template(.matrix(rows: 2, columns: 2), [Slot(text: "3.14"), Slot(text: "x"), Slot(text: "10"), Slot(text: "y")],
                     alignments: [.decimal, .center], verticalAlignment: .top)
    #expect(LaTeXWriter.latex(eq(m)) == "\\begin{array}[t]{r@{}lc}3&.14&x\\\\10&&y\\end{array}")
    // Only a vertical alignment: still an array, so [b] is kept.
    let b = Template(.matrix(rows: 1, columns: 1), [Slot(text: "x")], verticalAlignment: .bottom)
    #expect(LaTeXWriter.latex(eq(b)) == "\\begin{array}[b]{c}x\\end{array}")
}

@Test func pagesPileAlignedAtEqualsIsAligned() {
    #expect(PagesLaTeX.make(eq(pile)).latex == "\\begin{aligned}a&{}=b\\\\cc&{}<d\\\\e&\\end{aligned}")
}

@Test func mathMLSplitsAlignedColumnsAndKeepsVerticalAlignment() {
    let out = MathMLWriter.mathML(eq(pile))
    #expect(out.contains("<mtable columnalign=\"right left\" columnspacing=\"0em\">"), "\(out)")
    #expect(out.contains("<mtd><mrow><mi>a</mi></mrow></mtd><mtd><mrow><mo>=</mo><mi>b</mi></mrow></mtd>"), "\(out)")
    let m = Template(.matrix(rows: 2, columns: 2), (0..<4).map { _ in Slot(text: "1") },
                     alignments: [.center, .decimal], verticalAlignment: .bottom, rowAlignments: [.top, .baseline])
    let mo = MathMLWriter.mathML(eq(m))
    #expect(mo.contains("<mtable columnalign=\"center right left\" align=\"baseline -1\" columnspacing=\"0.8em 0em\" rowalign=\"top baseline\">"), "\(mo)")
}
