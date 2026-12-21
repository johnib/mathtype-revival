import Testing
import MathCore
@testable import MathExport

// #130: the Pages equation fallback types LaTeX into Insert > Equation, which takes only a
// subset of LaTeX. PagesLaTeX writes a variant Pages takes, or names what it cannot write.

private func eq(_ items: [Item]) -> Equation { Equation(root: Slot(items: items)) }

@Test func pagesLaTeXIsTheFullLaTeXWhenEverythingIsSupported() throws {
    let e = eq(Slot(text: "x+1").items + [.template(Template(.fraction, [Slot(text: "a"), Slot(text: "b")]))])
    let p = PagesLaTeX.make(e)
    #expect(p.unsupported.isEmpty)
    #expect(p.latex == LaTeXWriter.latex(e))
}

/// A symbol whose command Pages does not take is written as its Unicode character.
@Test func unsupportedSymbolCommandsBecomeTheCharacter() {
    for s in PagesLaTeX.unicodeFallbackSamples {
        let p = PagesLaTeX.make(eq([.char(Char(s, style: .extraMath))]))
        #expect(p.unsupported.isEmpty, "\(s)")
        #expect(p.latex == String(Character(s)), "\(s): \(p.latex)")
    }
}

/// Copy as LaTeX keeps the full commands.
@Test func copyAsLaTeXKeepsTheCommands() {
    #expect(LaTeXWriter.latex(eq([.char(Char("\u{25AD}", style: .extraMath))])) == "\\hrectangle")
}

/// A template whose command Pages does not take cannot be replaced: it is named.
@Test func unsupportedTemplateCommandsAreNamed() {
    let p = PagesLaTeX.make(eq([.template(Template(.squareRoot, [Slot(text: "x")]))]), unsupported: ["sqrt"])
    #expect(p.unsupported == ["sqrt"])
    #expect(p.latex == "\\sqrt{x}")
    let none = PagesLaTeX.make(eq([.template(Template(.squareRoot, [Slot(text: "x")]))]))
    #expect(none.unsupported.isEmpty)
}

/// What Pages is given never names a command on the unsupported list.
@Test func pagesLaTeXUsesNoUnsupportedCommand() {
    var items: [Item] = LaTeXWriter.symbols.keys.map { .char(Char($0)) }
    items += TemplateKind.allCases.map { .template(Template($0)) }
    let p = PagesLaTeX.make(eq(items))
    let used = Set(LaTeXWriter.controlWords(in: p.latex))
    #expect(used.isDisjoint(with: PagesLaTeX.unsupportedCommands.subtracting(p.unsupported)))
    #expect(Set(p.unsupported).isSubset(of: PagesLaTeX.unsupportedCommands))
}
