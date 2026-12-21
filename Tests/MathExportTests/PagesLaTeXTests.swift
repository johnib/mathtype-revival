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

/// A symbol whose command Pages rejects is named (Pages rejects the raw character too).
@Test func unsupportedSymbolsAreNamed() {
    let p = PagesLaTeX.make(eq([.char(Char("\u{25AD}", style: .extraMath))]))
    #expect(p.unsupported == ["hrectangle"])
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

/// What Pages is given never names an unsupported command unless it is reported.
@Test func everyUnsupportedCommandIsReported() {
    var items: [Item] = LaTeXWriter.symbols.keys.map { .char(Char($0)) }
    items += TemplateKind.allCases.map { .template(Template($0)) }
    let p = PagesLaTeX.make(eq(items))
    let used = Set(LaTeXWriter.controlWords(in: p.latex))
    #expect(used.intersection(PagesLaTeX.unsupportedCommands) == Set(p.unsupported))
    #expect(!used.contains("llbracket") && !used.contains("rrbracket"))
}
