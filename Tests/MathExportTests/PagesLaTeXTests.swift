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
    let p = PagesLaTeX.make(eq([.template(Template(.box(.all), [Slot(text: "x")]))]))
    #expect(p.unsupported == ["boxed"])
    let own = PagesLaTeX.make(eq([.template(Template(.squareRoot, [Slot(text: "x")]))]), unsupported: ["sqrt"])
    #expect(own.unsupported == ["sqrt"])
}

/// After the rewrites only boxes, bracket accents and X / down strikes are refused.
@Test func onlyTheseConstructsAreRefused() {
    var items: [Item] = LaTeXWriter.symbols.keys.map { .char(Char($0)) }
    items += TemplateKind.allCases.map { .template(Template($0)) }
    items += Embellishment.allCases.map { .char(Char("x", embellishments: [$0])) }
    items += MathSpace.all.map { .char(Char($0, style: .text)) }
    let p = PagesLaTeX.make(eq(items))
    #expect(p.unsupported == ["bcancel", "boxed", "overbracket", "underbracket", "xcancel"])
    let symbolsOnly = PagesLaTeX.make(eq(LaTeXWriter.symbols.keys.map { .char(Char($0)) }))
    #expect(symbolsOnly.unsupported.isEmpty, "every symbol has a Pages form")
}
