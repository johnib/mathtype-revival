// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
import MathCore
@testable import MathExport

// #503: equations whose LaTeX had errors: rows that start with a bracket or a star, two superscripts on
// one base, and a bracket inside an optional argument. The property test in PropertyTests checks random
// equations for the same errors.

private func latex(_ items: [Item]) -> String { LaTeXWriter.latex(Equation(root: Slot(items: items))) }
private func t(_ k: TemplateKind, _ slots: String...) -> Item { .template(Template(k, slots.map { Slot(text: $0) })) }
private func chars(_ s: String) -> [Item] { Slot(text: s).items }

/// `\\` reads a `[` after it as the space after the row, and drops a `*`.
@Test func aRowThatStartsWithABracketOrAStar() {
    #expect(latex([t(.pile, "x>0", "[0,1]")]) == "\\begin{array}{l}x>0\\\\{}[0,1]\\end{array}")
    #expect(latex([t(.pile, "a", "*b", "c")]) == "\\begin{array}{l}a\\\\{}*b\\\\c\\end{array}")
    #expect(latex([t(.matrix(rows: 2, columns: 2), "[a", "b]", "[c", "[d")])
            == "\\begin{matrix}[a&b]\\\\{}[c&[d\\end{matrix}")
    var lined = Template(.matrix(rows: 3, columns: 1), ["[a", "[b", "[c"].map { Slot(text: $0) })
    lined.rowLines = [.solid]
    #expect(latex([.template(lined)]) == "\\begin{array}{c}[a\\\\\\hline {}[b\\\\{}[c\\end{array}")
    // \begin{aligned} (the Pages dialog) reads a bracket too.
    let pages = { (align: HAlignment) in
        var p = Template(.pile, [Slot(text: "[a"), Slot(text: "[b")])
        p.alignments = [align]
        return LaTeXWriter.latex(Slot(items: [.template(p)]), pages: true)
    }
    #expect(pages(.right) == "\\begin{aligned}{}[a&\\\\{}[b&\\end{aligned}")
    #expect(pages(.left) == "\\begin{aligned}&[a\\\\&[b\\end{aligned}")
    #expect(pages(.center) == "\\begin{matrix}[a\\\\{}[b\\end{matrix}")
}

/// TeX does not count an empty last row, for example after Return at the end of the last line.
@Test func anEmptyRowIsARow() {
    #expect(latex([t(.pile, "a", "")]) == "\\begin{array}{l}a\\\\{}\\end{array}")
    #expect(latex([t(.matrix(rows: 2, columns: 1), "a", "")]) == "\\begin{matrix}a\\\\{}\\end{matrix}")
    #expect(latex([t(.matrix(rows: 2, columns: 2), "a", "b", "", "")]) == "\\begin{matrix}a&b\\\\&\\end{matrix}")
}

/// A prime or a degree sign is a superscript for TeX: a second one on the same base is an error.
@Test func twoSuperscriptsOnOneBase() {
    let sq = t(.superscript, "2")
    #expect(latex(chars("x") + [sq] + chars("\u{B0}")) == "x^{2}{}^{\\circ}")
    #expect(latex(chars("x") + [sq] + chars("\u{2032}")) == "x^{2}{}'")
    #expect(latex(chars("C\u{B0}") + [sq]) == "C^{\\circ}{}^{2}")
    #expect(latex(chars("90\u{B0}\u{2032}")) == "90^{\\circ}{}'")
    #expect(latex([.char(Char("\u{B0}", embellishments: [.prime]))]) == "{^{\\circ}}'")
    // f'' ^2: TeX joins primes and the superscript directly after them, but not after a subscript.
    #expect(latex(chars("f\u{2032}\u{2032}") + [sq]) == "f''^{2}")
    #expect(latex([.char(Char("f", embellishments: [.prime])), sq]) == "f'^{2}")
    #expect(latex(chars("f\u{2032}") + [t(.subSuperscript, "i", "2")]) == "f'{}_{i}^{2}")
    #expect(latex(chars("f\u{2032}") + [t(.subscript, "i")]) == "f'_{i}")
    let lines = Item.template(Template(.subSuperscript, [Slot(items: [t(.pile, "a", "[b")]), Slot(text: "2")]))
    #expect(latex(chars("f\u{2032}") + [lines]) == "f'{}_{\\begin{array}{l}a\\\\{}[b\\end{array}}^{2}")
    #expect(latex(chars("x") + [t(.subscript, "i")] + chars("\u{2032}") + [t(.subscript, "j")]) == "x_{i}'{}_{j}")
    #expect(latex(chars("x") + [t(.subscript, "i")] + chars("\u{B0}")) == "x_{i}^{\\circ}")
    // The operand ends with a script, and one more follows the operator.
    let sum = Item.template(Template(.bigOperator(.sum, .none), [Slot(items: chars("x") + [sq])]))
    #expect(latex([sum, t(.superscript, "3")]) == "\\sum x^{2}{}^{3}")
    #expect(latex([t(.bigOperator(.integral, .subSup), "\u{2032}", "0", "1")]) == "\\int\\nolimits_{0}^{1} {}'")
    // An escaped _ is not a script.
    #expect(latex(chars("_") + [.char(Char("a", color: EquationColor(red: 1, green: 2, blue: 3)))] + [t(.subscript, "i")])
            == "\\_{\\color[RGB]{1,2,3}a}_{i}")
}

/// `\sqrt[` and `\xrightarrow[` end at the first `]`.
@Test func aBracketInAnOptionalArgument() {
    #expect(latex([t(.nthRoot, "x", "[n]")]) == "\\sqrt[{[n]}]{x}")
    #expect(latex([t(.nthRoot, "x", "n")]) == "\\sqrt[n]{x}")
    #expect(latex([t(.labeledArrow(.right, .lower), "[a]")]) == "\\xrightarrow[{[a]}]{}")
    #expect(latex([t(.labeledArrow(.left, .both), "a", "b]")]) == "\\xleftarrow[{b]}]{a}")
}
