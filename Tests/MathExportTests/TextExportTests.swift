// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
import MathCore
@testable import MathExport

private typealias S = Samples

private func styled(_ text: String, _ style: Style) -> [Item] {
    text.unicodeScalars.map { .char(Char($0, style: style)) }
}

private func eq(_ parts: [Item]...) -> Equation { Equation(root: Slot(items: parts.flatMap { $0 })) }
private func chars(_ text: String) -> [Item] { Slot(text: text).items }

/// Equation, LaTeX, for the golden test.
private let latexGolden: [(String, Equation, String)] = [
    ("demo", S.demo, "x^{2}+\\frac{1}{2}+\\sqrt{y}"),
    ("fenced-fraction", S.fencedFraction, "\\left(\\frac{a}{b}\\right)^{2}"),
    ("nested-fraction", S.nestedFraction, "\\frac{1+\\frac{1}{x}}{y-1}=z"),
    ("roots", S.roots, "\\sqrt[3]{x}+\\sqrt{\\frac{a}{b}}"),
    ("scripts", S.scripts, "a_{i}^{2}+x_{j}+e^{x^{2}}"),
    ("fences", S.fences, "\\left|z\\right|+\\left[m\\right]+\\left\\{k\\right\\}"),
    ("other-fractions", S.otherFractions, "{}^{1}/_{4}+{p}/{q}+\\tfrac{1}{2}"),
    ("empty-slots", S.empty, "x^{}+\\frac{}{}"),
    ("sin-squared", eq(chars("sin"), [S.t(.superscript, S.s("2"))], chars("x")), "\\sin^{2}x"),
    ("greek", eq(chars("\u{3B1}x+\u{3B2}=\u{393}")), "\\alpha x+\\beta=\\Gamma"),
    ("relations", eq(chars("a\u{2264}b\u{2260}c\u{00B1}d\u{2212}e")), "a\\le b\\ne c\\pm d-e"),
    ("text-style", eq(styled("if ", .text), chars("x>0")), "\\text{if }x>0"),
    ("script-without-base", eq([S.t(.superscript, S.s("2"))], chars("x"), [S.t(.superscript, S.s("2")),
                                                                         S.t(.subscript, S.s("i"))]),
     "{}^{2}x^{2}{}_{i}"),
    ("log-base", eq(chars("log"), [S.t(.subscript, S.s("2"))], chars("n")), "\\log_{2}n"),
    ("limit", eq(chars("lim"), [S.t(.subscript, S.s("x\u{2192}0"))], chars("sinhx")),
     "\\lim\\nolimits_{x\\to0}\\sinh x"), // at the side, as in the picture (#543)
    ("specials", eq(chars("{a}%&#_")), "\\{a\\}\\%\\&\\#\\_"),
    // M4
    ("m4-sum", S.sum, "\\sum\\limits_{i=1}^{n} i^{2}=\\frac{n(n+1)}{2}"),
    ("m4-integral", eq([S.t(.bigOperator(.integral, .subSup), S.s("f"), S.s("0"), S.s("1"))]), "\\int\\nolimits_{0}^{1} f"),
    ("m4-matrix", eq([S.t(.parentheses, S.s(S.t(.matrix(rows: 2, columns: 2), S.s("a"), S.s("b"), S.s("c"), S.s("d"))))]),
     "\\left(\\begin{matrix}a&b\\\\c&d\\end{matrix}\\right)"),
    ("m4-limit", S.limit, "\\lim\\limits_{x\\to\\infty}\\frac{1}{x}=0"),
    ("m4-fences", eq([S.t(.fence(open: "\u{27E8}", close: "\u{27E9}"), S.s("v")), S.t(.fence(open: "{", close: nil), S.s("x"))]),
     "\\left\\langle v\\right\\rangle\\left\\{x\\right."),
    ("m4-arrow", eq(chars("A"), [S.t(.labeledArrow(.right, .both), S.s("f"), S.s("g"))], chars("B")), "A\\xrightarrow[g]{f}B"),
    ("m4-embellishments", eq([S.ce("x", .prime), S.ce("v", .rightArrow), S.ce("y", .dot2)]), "x'\\vec{v}\\ddot{y}"),
    ("m4-bars", eq([S.t(.bar(.over), S.s("AB")), S.t(.accent(.underBrace), S.s("x"))]), "\\overline{AB}\\underbrace{x}"),
    // #69
    ("braket", eq([S.t(.braKet, S.s("a"), S.s("b"))]), "\\left\\langle a\\middle|b\\right\\rangle"),
    ("reduced-diagonal", eq([S.t(.reducedDiagonalFraction, S.s("1"), S.s("2"))]),
     "{}^{\\scriptscriptstyle 1}/_{\\scriptscriptstyle 2}"),
    ("long-division", eq(chars("3"), [S.t(.longDivisionWithQuotient, S.s("126"), S.s("42"))]),
     "3\\overset{42}{\\left)\\overline{126}\\right.}"),
    ("left-scripts", eq([S.t(.leftSubSuperscript, S.s("6"), S.s("14"))], chars("C")), "{}_{6}^{14}C"),
    ("generic-operator", eq([S.t(.largeOperator(.subSup), S.s("\u{2295}"), S.s("i"), S.s("n"))], chars("V")),
     "\\mathop{\\oplus}\\nolimits_{i}^{n}V"),
    ("generic-operator-over", eq([S.t(.largeOperator(.over), S.s("\u{2295}"), S.s("n"))]), "\\mathop{\\oplus}\\limits^{n}"),
    ("vector-function", eq(styled("v", .vectorMatrix), chars("="), styled("Re", .function), chars("z")),
     "\\mathbf{v}=\\mathrm{Re}z"),
]

@Test(arguments: latexGolden.map(\.0))
func latexGoldens(name: String) throws {
    let (_, e, expected) = try #require(latexGolden.first { $0.0 == name })
    #expect(LaTeXWriter.latex(e) == expected)
}

/// Balanced braces (escaped `\{ \}` aside), matching `\left`/`\right`, `\sqrt[` closed, and
/// only control words the writer knows.
private func checkLaTeX(_ s: String) -> [String] {
    var problems: [String] = []
    var depth = 0, bracket = 0
    let a = Array(s.unicodeScalars)
    var i = 0
    while i < a.count {
        if a[i] == "\\" { i += 2; continue }
        if a[i] == "{" { depth += 1 }
        if a[i] == "}" { depth -= 1; if depth < 0 { problems.append("} without {") } }
        if a[i] == "[", i >= 5, String(String.UnicodeScalarView(a[(i - 5)..<i])) == "\\sqrt" { bracket += 1 }
        if a[i] == "]", bracket > 0, depth == 0 { bracket -= 1 }
        i += 1
    }
    if depth != 0 { problems.append("unbalanced braces (\(depth))") }
    let words = LaTeXWriter.controlWords(in: s)
    if words.filter({ $0 == "left" }).count != words.filter({ $0 == "right" }).count {
        problems.append("\\left and \\right do not match")
    }
    let known = LaTeXWriter.knownCommands
    for w in words where !known.contains(w) { problems.append("unknown command \\\(w)") }
    return problems
}

@Test(arguments: latexGolden.map(\.0))
func latexIsWellFormed(name: String) throws {
    let e = try #require(latexGolden.first { $0.0 == name }).1
    #expect(checkLaTeX(LaTeXWriter.latex(e)) == [])
}

@Test func latexCheckerCatchesBadOutput() {
    #expect(!checkLaTeX("\\frac{1}{2").isEmpty)
    #expect(!checkLaTeX("\\left(x").isEmpty)
    #expect(!checkLaTeX("\\frobnicate{x}").isEmpty)
    #expect(checkLaTeX("\\left\\{x\\right\\}") == [])
}

/// Every template kind, alone and with filled slots, nested in a fraction.
private func everyKind() -> [(TemplateKind, Equation)] {
    TemplateKind.allCases.map { k in
        let slots = (0..<k.slotCount).map { Slot(text: ["a", "b", "c"][$0 % 3]) }
        return (k, eq(chars("x"), [.template(Template(k, slots))], chars("+"),
                      [S.t(.fraction, Slot(items: [.template(Template(k, in: .full))]), S.s("2"))]))
    }
}

/// Fails when a template kind (new in MathCore) has no LaTeX mapping: add it to
/// `LaTeXWriter.templates`.
@Test(arguments: TemplateKind.allCases)
func everyTemplateKindHasALaTeXMapping(kind: TemplateKind) {
    #expect(LaTeXWriter.templates[kind] != nil, "add \(kind) to LaTeXWriter.templates")
}

/// Fails when a template kind has no MathML mapping: add it to `MathMLWriter.templates`.
@Test(arguments: TemplateKind.allCases)
func everyTemplateKindHasAMathMLMapping(kind: TemplateKind) {
    #expect(MathMLWriter.templates[kind] != nil, "add \(kind) to MathMLWriter.templates")
}

@Test func everyTemplateKindGivesWellFormedOutput() throws {
    for (kind, e) in everyKind() {
        let latex = LaTeXWriter.latex(e)
        #expect(checkLaTeX(latex) == [], "\(kind): \(latex)")
        let ml = MathMLWriter.mathML(e)
        #expect(mathMLProblems(ml) == nil, "\(kind): \(ml)")
    }
}

private let mathMLGolden: [(String, Equation, String)] = [
    ("demo", S.demo,
     "<mrow><msup><mi>x</mi><mrow><mn>2</mn></mrow></msup><mo>+</mo><mfrac><mrow><mn>1</mn></mrow><mrow><mn>2</mn></mrow></mfrac><mo>+</mo><msqrt><mrow><mi>y</mi></mrow></msqrt></mrow>"),
    ("roots", S.roots,
     "<mrow><mroot><mrow><mi>x</mi></mrow><mrow><mn>3</mn></mrow></mroot><mo>+</mo><msqrt><mrow><mfrac><mrow><mi>a</mi></mrow><mrow><mi>b</mi></mrow></mfrac></mrow></msqrt></mrow>"),
    ("sin-squared", eq(chars("sin"), [S.t(.superscript, S.s("2"))], chars("x")),
     "<mrow><msup><mi>sin</mi><mrow><mn>2</mn></mrow></msup><mo>&#x2061;</mo><mi>x</mi></mrow>"),
    ("numbers-and-text", eq(chars("12x<3"), styled(" if", .text)),
     "<mrow><mn>12</mn><mi>x</mi><mo>&lt;</mo><mn>3</mn><mtext> if</mtext></mrow>"),
    ("fence", eq([S.t(.absoluteValue, S.s("z"))], chars("-1")),
     "<mrow><mrow><mo fence=\"true\" stretchy=\"true\">|</mo><mrow><mi>z</mi></mrow><mo fence=\"true\" stretchy=\"true\">|</mo></mrow><mo>\u{2212}</mo><mn>1</mn></mrow>"),
    ("m4-sum", eq([S.t(.bigOperator(.sum, .underOver), S.s("i"), S.s("k"), S.s("n"))]),
     "<mrow><mrow><munderover><mo largeop=\"true\" movablelimits=\"false\">∑</mo><mrow><mi>k</mi></mrow><mrow><mi>n</mi></mrow></munderover><mrow><mi>i</mi></mrow></mrow></mrow>"),
    ("m4-matrix", eq([S.t(.matrix(rows: 1, columns: 2), S.s("a"), S.s("b"))]),
     "<mrow><mtable><mtr><mtd><mrow><mi>a</mi></mrow></mtd><mtd><mrow><mi>b</mi></mrow></mtd></mtr></mtable></mrow>"),
    ("m4-dot", eq([S.ce("x", .dot)]), "<mrow><mover accent=\"true\"><mi>x</mi><mo>\u{02D9}</mo></mover></mrow>"),
    ("script-without-base", eq([S.t(.subSuperscript, S.s("i"), S.s("2"))]),
     "<mrow><msubsup><mrow/><mrow><mi>i</mi></mrow><mrow><mn>2</mn></mrow></msubsup></mrow>"),
    // #69: left scripts take the next element as their base.
    ("left-scripts", eq([S.t(.leftSubSuperscript, S.s("6"), S.s("14"))], chars("C+")),
     "<mrow><mmultiscripts><mi>C</mi><mprescripts/><mrow><mn>6</mn></mrow><mrow><mn>14</mn></mrow></mmultiscripts><mo>+</mo></mrow>"),
    ("left-sup-at-end", eq(chars("a"), [S.t(.leftSuperscript, S.s("2"))]),
     "<mrow><mi>a</mi><mmultiscripts><mrow/><mprescripts/><none/><mrow><mn>2</mn></mrow></mmultiscripts></mrow>"),
    ("long-division", eq(chars("3"), [S.t(.longDivision, S.s("126"))]),
     "<mrow><mn>3</mn><menclose notation=\"longdiv\"><mrow><mn>126</mn></mrow></menclose></mrow>"),
    ("braket", eq([S.t(.braKet, S.s("a"), S.s("b"))]),
     "<mrow><mrow><mo fence=\"true\" stretchy=\"true\">\u{27E8}</mo><mrow><mi>a</mi></mrow><mo stretchy=\"true\">|</mo><mrow><mi>b</mi></mrow><mo fence=\"true\" stretchy=\"true\">\u{27E9}</mo></mrow></mrow>"),
    ("generic-operator", eq([S.t(.largeOperator(.under), S.s("\u{2295}"), S.s("i"))]),
     "<mrow><munder><mstyle displaystyle=\"true\"><mrow><mo>\u{2295}</mo></mrow></mstyle><mrow><mi>i</mi></mrow></munder></mrow>"),
]

@Test(arguments: mathMLGolden.map(\.0))
func mathMLGoldens(name: String) throws {
    let (_, e, expected) = try #require(mathMLGolden.first { $0.0 == name })
    let ml = MathMLWriter.mathML(e)
    #expect(ml == "<math xmlns=\"http://www.w3.org/1998/Math/MathML\" display=\"inline\">\(expected)</math>")
}

/// nil when the MathML parses as XML in the MathML namespace with a known element set.
private func mathMLProblems(_ s: String) -> String? {
    do {
        let doc = try XMLDocument(xmlString: s, options: [])
        guard let root = doc.rootElement(), root.name == "math", root.uri == MathMLWriter.namespace else {
            return "root is not <math> in the MathML namespace"
        }
        let known: Set<String> = ["math", "mrow", "mi", "mn", "mo", "mtext", "mspace", "mfrac", "msup", "msub",
                                  "msubsup", "msqrt", "mroot", "mstyle",
                                  "mover", "munder", "munderover", "mtable", "mtr", "mtd", "menclose",
                                  "mmultiscripts", "mprescripts", "none"]
        var stack: [XMLNode] = [root]
        while let n = stack.popLast() {
            if let e = n as? XMLElement {
                guard let name = e.name, known.contains(name) else { return "unknown element \(e.name ?? "?")" }
                let kids = e.children?.compactMap { $0 as? XMLElement } ?? []
                let need: [String: Int] = ["mfrac": 2, "msup": 2, "msub": 2, "msubsup": 3, "mroot": 2,
                                           "mover": 2, "munder": 2, "munderover": 3]
                if let n = need[name], kids.count != n { return "<\(name)> has \(kids.count) children" }
            }
            stack.append(contentsOf: n.children ?? [])
        }
        return nil
    } catch {
        return "not XML: \(error)"
    }
}

@Test(arguments: latexGolden.map(\.0))
func mathMLIsWellFormed(name: String) throws {
    let e = try #require(latexGolden.first { $0.0 == name }).1
    let ml = MathMLWriter.mathML(e)
    #expect(mathMLProblems(ml) == nil, "\(ml)")
}

// MARK: Minus (#82)

@Test func typedMinusExportsAsMinus() {
    var s = EditorState()
    s.insert(text: "b-4")
    #expect(LaTeXWriter.latex(s.equation) == "b-4")
    #expect(MathMLWriter.mathML(s.equation).contains("<mo>\u{2212}</mo>"))
    // A saved Math-style hyphen too; a Text-style hyphen stays a hyphen.
    let legacy = eq(chars("b-4"))
    #expect(LaTeXWriter.latex(legacy) == "b-4")
    #expect(MathMLWriter.mathML(legacy).contains("<mo>\u{2212}</mo>"))
    let text = eq(styled("a-b", .text))
    #expect(LaTeXWriter.latex(text) == "\\text{a-b}")
    #expect(MathMLWriter.mathML(text).contains("<mtext>a-b</mtext>"))
}

/// #90: MathType spaces (Text style) export as math spaces, not as text characters.
@Test func mathTypeSpacesExportAsSpaces() {
    let spaces = MathSpace.all.map { Item.char(Char($0, style: .text)) }
    var items: [Item] = []
    for s in spaces { items += chars("a") + [s] }
    let e = eq(items, chars("b"))
    let latex = LaTeXWriter.latex(e)
    #expect(latex == "aa\\hspace{1pt}a\\,a\\;a\\quad b", "\(latex)")
    #expect(checkLaTeX(latex) == [])
    let ml = MathMLWriter.mathML(e)
    for w in ["0em", "1pt", "0.1667em", "0.3333em", "1em"] { #expect(ml.contains("<mspace width=\"\(w)\"/>"), "\(w)") }
    #expect(!ml.contains("<mtext>"))
    // Inside a Text run the space splits the run.
    let t = eq(styled("ab", .text), [Item.char(Char(MathSpace.thin, style: .text))], styled("cd", .text))
    #expect(LaTeXWriter.latex(t) == "\\text{ab}\\,\\text{cd}")
}
