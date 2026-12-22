// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
import MathCore
@testable import MathExport

// #502: each mark (embellishment) is in the LaTeX and in the MathML, on characters of each style, in
// each template. The writers join some characters into runs (\mathbf{}, \text{}, \mathrm{}, <mn>); a
// character with a mark is an item of its own there.

private func eq(_ items: [Item]) -> Equation { Equation(root: Slot(items: items)) }
private func ch(_ s: Unicode.Scalar, _ style: Style? = nil, _ marks: [Embellishment] = []) -> Item {
    .char(Char(s, style: style, embellishments: marks))
}
private func latex(_ items: [Item]) -> String { LaTeXWriter.latex(eq(items)) }
/// The MathML inside `<math><mrow>`.
private func mathML(_ items: [Item]) -> String {
    let ml = MathMLWriter.row(Slot(items: items))
    return String(ml.dropFirst("<mrow>".count).dropLast("</mrow>".count))
}
private func parses(_ xml: String) -> Bool { (try? XMLDocument(xmlString: xml, options: [])) != nil }

/// What a mark puts around its character: the text before and after it.
private func around(_ mark: Embellishment, _ write: (String, [Embellishment]) -> String) -> [String] {
    write("@", [mark]).components(separatedBy: "@").filter { !$0.isEmpty }
}

@Test func marksOnRunsInLaTeX() {
    #expect(latex([ch("v", .vectorMatrix, [.rightArrow])]) == "\\vec{\\mathbf{v}}")
    #expect(latex([ch("a", .vectorMatrix), ch("v", .vectorMatrix, [.hat]), ch("b", .vectorMatrix)])
            == "\\mathbf{a}\\hat{\\mathbf{v}}\\mathbf{b}")
    #expect(latex([ch("n", .vectorMatrix, [.prime])]) == "\\mathbf{n}'")
    #expect(latex([ch("a", .text), ch("v", .text, [.rightArrow])]) == "\\text{a}\\vec{\\text{v}}")
    #expect(latex([ch("0"), ch("."), ch("3", nil, [.overBar])]) == "0.\\bar{3}")
    // A function name: a prime after it keeps the command; another mark is inside the name.
    let sin: (Embellishment) -> [Item] = { [ch("s"), ch("i"), ch("n", nil, [$0]), ch("x")] }
    #expect(latex(sin(.prime)) == "\\sin'x")
    #expect(latex(sin(.overBar)) == "\\mathrm{si\\bar{n}}x")
    #expect(latex([ch("a", .function, [.prime]), ch("b", .function)]) == "\\mathrm{a}'\\mathrm{b}")
    #expect(latex([ch("d", .function, [.not])]) == "\\not{\\mathrm{d}}")
}

@Test func marksOnRunsInMathML() {
    #expect(mathML([ch("0"), ch("."), ch("3", nil, [.overBar])])
            == "<mn>0</mn><mo>.</mo><mover accent=\"true\"><mn>3</mn><mo>\u{AF}</mo></mover>")
    #expect(mathML([ch("1"), ch("2", nil, [.dot]), ch("3"), ch("4")])
            == "<mn>1</mn><mover accent=\"true\"><mn>2</mn><mo>\u{02D9}</mo></mover><mn>34</mn>")
    #expect(mathML([ch("a", .text), ch("v", .text, [.rightArrow])])
            == "<mtext>a</mtext><mover accent=\"true\"><mtext>v</mtext><mo>\u{2192}</mo></mover>")
    #expect(mathML([ch("s"), ch("i"), ch("n", nil, [.prime])]) == "<msup><mi>sin</mi><mo>\u{2032}</mo></msup><mo>&#x2061;</mo>")
    #expect(mathML([ch("s"), ch("i"), ch("n", nil, [.overBar])])
            == "<mrow><mi>si</mi><mover accent=\"true\"><mi mathvariant=\"normal\">n</mi><mo>\u{AF}</mo></mover></mrow><mo>&#x2061;</mo>")
    // One upright letter: <mi> of one letter is italic without mathvariant.
    #expect(mathML([ch("d", .function)]) == "<mi mathvariant=\"normal\">d</mi><mo>&#x2061;</mo>")
}

/// A text run ends before a character of the Math style that is not a letter.
@Test func aTextRunEndsBeforeAMathStyleBracket() {
    #expect(mathML([ch("i", .text), ch("f", .text), ch("("), ch("x"), ch(")")])
            == "<mtext>if</mtext><mo>(</mo><mi>x</mi><mo>)</mo>")
}

/// Bold characters that are not letters: \mathbf and <mi> do not make them bold.
@Test func boldDigitsGreekAndSymbols() {
    func bold(_ s: String) -> [Item] { s.unicodeScalars.map { ch($0, .vectorMatrix) } }
    #expect(latex(bold("A0")) == "\\mathbf{A0}")
    #expect(latex(bold("\u{3B1}")) == "\\boldsymbol{\\alpha}")
    #expect(latex(bold("\u{393}")) == "\\mathbf{\\Gamma}", "\\mathbf has the Greek capitals")
    #expect(latex(bold("a+\u{3B2}b")) == "\\mathbf{a}\\boldsymbol{+\\beta}\\mathbf{b}")
    #expect(mathML(bold("0")) == "<mn mathvariant=\"bold\">0</mn>")
    #expect(mathML(bold("12a+")) == "<mn mathvariant=\"bold\">12</mn><mi mathvariant=\"bold\">a</mi><mo mathvariant=\"bold\">+</mo>")
    for style in [Style.variable, .user1, .user2, .extraMath, .symbol] {
        #expect(mathML([ch("7", style)]) == "<mn>7</mn>", "\(style)")
    }
}

/// Each mark on each style, for a letter, a digit, Greek and symbols.
@Test(arguments: Embellishment.allCases)
func eachMarkOnEachStyleIsInBothFormats(mark: Embellishment) {
    let tex = around(mark, LaTeXWriter.embellished), ml = around(mark, MathMLWriter.embellished)
    #expect(!tex.isEmpty && !ml.isEmpty)
    for style in [nil] + Style.allCases.map(Optional.some) {
        for s in "v3\u{3B1}\u{393}+\u{2264} \u{2006}".unicodeScalars {
            let where_ = "\(mark) on U+\(String(s.value, radix: 16)) in \(style.map { "\($0)" } ?? "Math")"
            // Alone, and between characters of the same style.
            for items in [[ch(s, style, [mark])], [ch("a", style), ch(s, style, [mark]), ch("b", style)]] {
                let l = latex(items), m = mathML(items)
                #expect(tex.allSatisfy(l.contains), "\(where_): \(l)")
                #expect(ml.allSatisfy(m.contains), "\(where_): \(m)")
                #expect(parses("<mrow>\(m)</mrow>"), "\(where_): \(m)")
                #expect(m.components(separatedBy: ml[0]).count == 2, "\(where_): the mark is there one time: \(m)")
            }
        }
    }
}

/// A bold letter with an arrow in each slot of each template.
@Test func aMarkInEachSlotOfEachTemplateIsInBothFormats() {
    let v = ch("v", .vectorMatrix, [.rightArrow])
    let m = mathML([v])
    for kind in TemplateKind.allCases {
        for marked in 0..<kind.slotCount {
            let slots = (0..<kind.slotCount).map { Slot(items: $0 == marked ? [v] : [ch("a")]) }
            let items = [Item.template(Template(kind, slots))]
            #expect(latex(items).contains("\\vec{\\mathbf{v}}"), "\(kind) slot \(marked): \(latex(items))")
            #expect(mathML(items).contains(m), "\(kind) slot \(marked): \(mathML(items))")
        }
        // The marked character as the base on the left of the template.
        let items = [v, .template(Template(kind, (0..<kind.slotCount).map { _ in Slot(text: "a") }))]
        #expect(latex(items).contains("\\vec{\\mathbf{v}}") && mathML(items).contains(m), "\(kind)")
    }
}

/// `<`, `>`, `&` and `"` are escaped also before a combining character: Swift sees the two as one
/// character. The color goes into the start tag also then.
@Test func charactersBeforeACombiningMarkAreEscaped() {
    for s in "<>&\"a".unicodeScalars {
        for style in [nil, Style.text, .number, .function, .vectorMatrix] {
            for color in [nil, EquationColor(red: 255, green: 0, blue: 0)] {
                let items = "\u{338}x".unicodeScalars.reduce(into: [Item.char(Char(s, style: style, color: color))]) {
                    $0.append(.char(Char($1, style: style, color: color)))
                } + [Item.char(Char("\u{301}", style: .text, color: color))]
                let m = mathML(items)
                #expect(parses("<mrow>\(m)</mrow>"), "\(m)")
                #expect(m.contains("mathcolor") == (color != nil))
            }
        }
    }
    #expect(MathMLWriter.escape("<\u{338}") == "&lt;\u{338}")
    #expect(MathMLWriter.escape("a\u{0}\u{FFFE}b") == "ab", "not allowed in XML")
}
