// SPDX-License-Identifier: LicenseRef-MITNC-1.0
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

/// #542: a line splits at its alignment mark, and the mark is not in the text.
@Test func theAlignmentMarkSplitsALine() {
    let marked = eq(Template(.pile, [Slot(text: "f=a"), Slot(text: "\u{2060}+b"), Slot(text: "c=d\u{2060}")], alignments: [.equals]))
    #expect(LaTeXWriter.latex(marked) == "\\begin{array}{r@{}l}f&{}=a\\\\&{}+b\\\\c=d&\\end{array}")
    #expect(PagesLaTeX.make(marked).latex == "\\begin{aligned}f&{}=a\\\\&{}+b\\\\c=d&\\end{aligned}")
    #expect(MathMLWriter.mathML(marked).contains("<mtr><mtd><mrow></mrow></mtd><mtd><mrow><mo>+</mo><mi>b</mi></mrow></mtd></mtr>"),
            "\(MathMLWriter.mathML(marked))")
    // Anywhere else it is a space with no width.
    let row = Equation(root: Slot(text: "a\u{2060}b"))
    #expect(LaTeXWriter.latex(row) == "ab" && MathMLWriter.mathML(row).contains("<mspace width=\"0em\"/>"))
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

@Test func partitionLinesAndEqualSizesInLaTeXAndMathML() {
    let cells = ["a", "b", "c", "d"].map { Slot(text: $0) }
    let m = Template(kind: .matrix(rows: 2, columns: 2), slots: cells, columnLines: [.solid], rowLines: [.dotted])
    #expect(LaTeXWriter.latex(eq(m)) == "\\begin{array}{c|c}a&b\\\\\\hline c&d\\end{array}")
    let out = MathMLWriter.mathML(eq(m))
    #expect(out.contains("<mtable columnalign=\"center center\" columnlines=\"solid\" rowlines=\"dashed\">"), "\(out)")
    var e = Template(kind: .matrix(rows: 1, columns: 2), slots: [Slot(text: "a"), Slot(text: "b")])
    e.equalColumnWidths = true
    e.equalRowHeights = true
    let eo = MathMLWriter.mathML(eq(e))
    #expect(eo.contains("equalrows=\"true\" equalcolumns=\"true\""), "\(eo)")
    #expect(LaTeXWriter.latex(eq(e)) == "\\begin{matrix}a&b\\end{matrix}", "no LaTeX form")
}
