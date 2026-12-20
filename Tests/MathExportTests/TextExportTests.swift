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
     "\\lim_{x\\to0}\\sinh x"),
    ("specials", eq(chars("{a}%&#_")), "\\{a\\}\\%\\&\\#\\_"),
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
    ("script-without-base", eq([S.t(.subSuperscript, S.s("i"), S.s("2"))]),
     "<mrow><msubsup><mrow/><mrow><mi>i</mi></mrow><mrow><mn>2</mn></mrow></msubsup></mrow>"),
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
                                  "msubsup", "msqrt", "mroot", "mstyle"]
        var stack: [XMLNode] = [root]
        while let n = stack.popLast() {
            if let e = n as? XMLElement {
                guard let name = e.name, known.contains(name) else { return "unknown element \(e.name ?? "?")" }
                let kids = e.children?.compactMap { $0 as? XMLElement } ?? []
                let need: [String: Int] = ["mfrac": 2, "msup": 2, "msub": 2, "msubsup": 3, "mroot": 2]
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
