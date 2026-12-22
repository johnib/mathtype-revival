// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
import MathCore
@testable import MathExport

// #130: the Pages equation fallback types LaTeX into Insert > Equation, which takes only part
// of LaTeX. PagesLaTeX rewrites what it can and names what Pages does not take.

private func eq(_ items: [Item]) -> Equation { Equation(root: Slot(items: items)) }

@Test func pagesLaTeXIsTheFullLaTeXWhenEverythingIsSupported() {
    let e = eq(Slot(text: "x+1").items + [.template(Template(.fraction, [Slot(text: "a"), Slot(text: "b")]))])
    let p = PagesLaTeX.make(e)
    #expect(p.unsupported.isEmpty)
    #expect(p.latex == LaTeXWriter.latex(e))
}

/// Measured on screen (#130): what Pages rejects, and the form it takes instead.
@Test(arguments: [
    ("\u{25AD}", "\\text{\u{25AD}}"), ("\u{25B1}", "\\text{\u{25B1}}"), ("\u{22F0}", "\\text{\u{22F0}}"),
    ("\u{21B5}", "\\text{\u{21B5}}"), ("\u{2921}", "\\text{\u{2921}}"), ("\u{019B}", "\\text{\u{019B}}"),
    ("\u{2259}", "\\overset{\\wedge}{=}"), ("\u{27E6}", "[\\!["),
] as [(String, String)])
func rejectedSymbolsAreRewritten(_ c: String, _ expected: String) throws {
    let s = try #require(c.unicodeScalars.first)
    let p = PagesLaTeX.make(eq([.char(Char(s, style: .extraMath))]))
    #expect(p.latex == expected)
    #expect(p.unsupported.isEmpty)
}

@Test func rejectedSpacesAndTextDaggerAreRewritten() {
    let p = PagesLaTeX.make(eq([.char(Char("a")), .char(Char(MathSpace.thin, style: .text)), .char(Char("b")),
                                .char(Char(MathSpace.thick, style: .text)), .char(Char(MathSpace.onePoint, style: .text)),
                                .char(Char(MathSpace.em, style: .text)), .char(Char("\u{2020}", style: .text))]))
    #expect(p.latex == "a\\text{\u{2006}}b\\text{\u{2004}}\\text{\u{200A}}\\quad\\text{\u{2020}}")
    #expect(p.unsupported.isEmpty)
}

/// No \begin{array} in Pages: a pile is aligned (left / right) or a matrix (center).
@Test func pilesAreAlignedNotArray() {
    let lines = [Slot(text: "a"), Slot(text: "b")]
    #expect(PagesLaTeX.make(eq([.template(Template(.pile, lines))])).latex == "\\begin{aligned}&a\\\\&b\\end{aligned}")
    #expect(PagesLaTeX.make(eq([.template(Template(.pile, lines, alignments: [.right]))])).latex
            == "\\begin{aligned}a&\\\\b&\\end{aligned}")
    #expect(PagesLaTeX.make(eq([.template(Template(.pile, lines, alignments: [.center]))])).latex
            == "\\begin{matrix}a\\\\b\\end{matrix}")
    // A matrix keeps \begin{matrix} (Pages has no \hfill or array: the column alignment is lost).
    let m = Template(.matrix(rows: 1, columns: 2), [Slot(text: "a"), Slot(text: "b")], alignments: [.left, .center])
    #expect(PagesLaTeX.make(eq([.template(m)])).latex == "\\begin{matrix}a&b\\end{matrix}")
    // Copy as LaTeX keeps the array.
    #expect(LaTeXWriter.latex(eq([.template(Template(.pile, lines))])).hasPrefix("\\begin{array}{l}"))
}

@Test func labeledArrowsWithoutXArrows() {
    let both = Template(.labeledArrow(.both, .both), [Slot(text: "a"), Slot(text: "b")])
    #expect(PagesLaTeX.make(eq([.template(both)])).latex == "\\overset{a}{\\underset{b}{\\longleftrightarrow}}")
    // \limits and \nolimits (#543) are for Copy as LaTeX only: Pages was measured with these forms.
    let lim = Slot(text: "lim"), x = Slot(text: "x")
    #expect(PagesLaTeX.make(eq([.template(Template(.limit(.under), [lim, x]))])).latex == "\\underset{x}{\\lim}")
    #expect(PagesLaTeX.make(eq(lim.items + [.template(Template(.subscript, [x]))])).latex == "\\lim_{x}")
    let harp = Template(.labeledArrow(.harpoons, .upper), [Slot(text: "a")])
    #expect(PagesLaTeX.make(eq([.template(harp)])).latex == "\\overset{a}{\\rightleftharpoons}")
    // \xrightarrow is fine in Pages.
    let right = Template(.labeledArrow(.right, .upper), [Slot(text: "a")])
    #expect(PagesLaTeX.make(eq([.template(right)])).latex == "\\xrightarrow{a}")
}

/// Copy as LaTeX keeps the full commands.
@Test func copyAsLaTeXKeepsTheCommands() {
    #expect(LaTeXWriter.latex(eq([.char(Char("\u{27E6}"))])) == "\\llbracket")
}

/// ⟦ ⟧ are rewritten as two brackets pulled together, as a symbol and as a fence.
@Test func whiteBracketsAreRewritten() {
    #expect(PagesLaTeX.make(eq([.char(Char("\u{27E6}")), .char(Char("x")), .char(Char("\u{27E7}"))])).latex == "[\\![ x]\\!]")
    let fence = Template(.fence(open: "\u{27E6}", close: "\u{27E7}"), [Slot(text: "x")])
    let p = PagesLaTeX.make(eq([.template(fence)]))
    #expect(p.latex == "\\left[\\!\\left[ x\\right]\\!\\right]")
    #expect(p.unsupported.isEmpty)
}

/// A template whose command Pages rejects is named.
@Test func unsupportedTemplateCommandsAreNamed() {
    let p = PagesLaTeX.make(eq([.template(Template(.accent(.overBracket), [Slot(text: "x")]))]))
    #expect(p.unsupported == ["overbracket"])
    let own = PagesLaTeX.make(eq([.template(Template(.squareRoot, [Slot(text: "x")]))]), unsupported: ["sqrt"])
    #expect(own.unsupported == ["sqrt"])
}

/// Boxes in Pages: lines from \overline, \underline and one-sided fences (#158; no \boxed or array).
@Test func pagesBoxesAreDrawnFromLines() {
    func box(_ s: BoxSides) -> String { PagesLaTeX.make(eq([.template(Template(.box(s), [Slot(text: "x")]))])).latex }
    #expect(box(.all) == "\\left|\\underline{\\overline{x}}\\right|")
    #expect(box([.top, .right]) == "\\left.\\overline{x}\\right|")
    #expect(box([.bottom, .left]) == "\\left|\\underline{x}\\right.")
}

/// No template's Pages form is an array (Pages rejects it, #130).
@Test func noPagesFormIsAnArray() {
    var items: [Item] = TemplateKind.allCases.map { .template(Template($0)) }
    items += (1...15).map { .template(Template(.box(BoxSides(rawValue: $0)))) }
    items.append(.template(Template(.matrix(rows: 1, columns: 2), [Slot(), Slot()], alignments: [.left, .right])))
    #expect(!PagesLaTeX.make(eq(items)).latex.contains("\\begin{array}"))
}

/// After the rewrites only boxes, bracket accents and X / down strikes are refused.
@Test func onlyTheseConstructsAreRefused() {
    var items: [Item] = LaTeXWriter.symbols.keys.map { .char(Char($0)) }
    items += TemplateKind.allCases.map { .template(Template($0)) }
    items += Embellishment.allCases.map { .char(Char("x", embellishments: [$0])) }
    items += MathSpace.all.map { .char(Char($0, style: .text)) }
    let p = PagesLaTeX.make(eq(items))
    #expect(p.unsupported == ["bcancel", "overbracket", "underbracket", "xcancel"])
    var boxes: [Item] = (1...15).map { .template(Template(.box(BoxSides(rawValue: $0)), [Slot(text: "x")])) }
    boxes += ArrowKind.allCases.flatMap { a in ArrowLabels.allCases.map { Item.template(Template(.labeledArrow(a, $0))) } }
    #expect(PagesLaTeX.make(eq(boxes)).unsupported.isEmpty, "boxes and labeled arrows have Pages forms (#158)")
    let symbolsOnly = PagesLaTeX.make(eq(LaTeXWriter.symbols.keys.map { .char(Char($0)) }))
    #expect(symbolsOnly.unsupported.isEmpty, "every symbol has a Pages form")
}
