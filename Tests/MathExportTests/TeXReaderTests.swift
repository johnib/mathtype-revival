// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
import MathCore
@testable import MathExport

// #249: a small TeX reader for TeX entry from the keyboard and pasted TeX.

private func read(_ s: String) -> Slot { Slot(items: TeXReader.items(s)) }
private func text(_ s: String) -> String { read(s).linearText }

@Test func lettersDigitsAndOperatorsAreCharacters() {
    #expect(text("x+2y=1") == "x+2y=1")
    #expect(text("a - b") == "a−b", "minus sign; spaces dropped")
    #expect(read("ab").items.allSatisfy { $0.char?.style == nil }, "Math style")
}

@Test func greekLettersLowerAndUpper() {
    #expect(text("\\alpha+\\omega") == "α+ω")
    #expect(text("\\Gamma\\Delta\\Omega") == "ΓΔΩ")
    #expect(read("\\theta").items[0].char?.style == .lcGreek && read("\\Theta").items[0].char?.style == .ucGreek)
    #expect(text("\\phi\\varphi") == "\u{03D5}\u{03C6}", "the export's \\phi / \\varphi (#154)")
}

@Test func symbolsFromTheList() {
    #expect(text("a\\cdot b\\times c\\pm d") == "a⋅b×c±d")
    #expect(text("x\\le y\\ge z\\ne 0") == "x≤y≥z≠0")
    #expect(text("\\leq\\geq\\neq") == "≤≥≠", "aliases")
    #expect(text("\\infty\\partial") == "∞∂")
}

@Test func fractions() {
    let s = read("\\frac{a+1}{2}")
    #expect(s.items.first?.template?.kind == .fraction)
    #expect(s.linearText == "(a+1)/(2)")
    #expect(text("\\frac12") == "(1)/(2)", "single-token arguments")
}

@Test func scriptsWithAndWithoutBraces() {
    #expect(text("x^2") == "x^(2)")
    #expect(text("x^{10}") == "x^(10)")
    #expect(text("a_i") == "a_(i)")
    #expect(read("x_1^2").items[1].template?.kind == .subSuperscript)
    #expect(text("x_1^2") == "x_(1)^(2)")
    #expect(text("x^2_1") == "x_(1)^(2)", "either order")
}

@Test func roots() {
    #expect(read("\\sqrt{x}").items[0].template?.kind == .squareRoot)
    #expect(text("\\sqrt{x+1}") == "√(x+1)")
    let n = read("\\sqrt[3]{x}").items[0].template
    #expect(n?.kind == .nthRoot && n?.slots[0].linearText == "x" && n?.slots[1].linearText == "3")
}

@Test func bigOperatorsWithLimits() {
    let sum = read("\\sum_{i=1}^{n} x").items[0].template
    #expect(sum?.kind == .bigOperator(.sum, .underOver))
    #expect(sum?.slots.map(\.linearText) == ["x", "i=1", "n"])
    #expect(read("\\int_0^1 f").items[0].template?.kind == .bigOperator(.integral, .subSup))
    #expect(read("\\prod_k a").items[0].template?.kind == .bigOperator(.product, .under))
    #expect(read("\\int f").items[0].template?.kind == .bigOperator(.integral, .none))
}

@Test func fences() {
    #expect(read("\\left(x\\right)").items[0].template?.kind == .parentheses)
    #expect(read("\\left[x\\right]").items[0].template?.kind == .brackets)
    #expect(read("\\left\\{x\\right\\}").items[0].template?.kind == .braces)
    #expect(read("\\left|x\\right|").items[0].template?.kind == .absoluteValue)
    #expect(read("\\left\\langle x\\right\\rangle").items[0].template?.kind == .fence(open: "⟨", close: "⟩"))
    #expect(read("\\left(x\\right.").items[0].template?.kind == .fence(open: "(", close: nil))
    #expect(text("\\left(\\frac{a}{b}\\right)") == "((a)/(b))")
}

@Test func unknownCommandsStayAsText() {
    let s = read("\\foo x")
    #expect(s.linearText == "\\foox")
    #expect(s.items.prefix(4).allSatisfy { $0.char?.style == .text })
    #expect(TeXReader.items("\\frac{a}").count > 0, "a missing argument is an empty slot, not a failure")
}

@Test func looksLikeTeX() {
    #expect(TeXReader.looksLikeTeX("\\frac{a}{b}") && TeXReader.looksLikeTeX("x^2"))
    #expect(!TeXReader.looksLikeTeX("x+1") && !TeXReader.looksLikeTeX("hello"))
}

// MARK: #514: what Copy as LaTeX writes, and the usual TeX

private func latex(_ s: Slot) -> String { LaTeXWriter.latex(Equation(root: s)) }

@Test func functionNames() {
    #expect(read("\\sin x").items == Slot(text: "sinx").items, "the letters of the Math style, as typed")
    #expect(latex(read("\\cos^{2}\\theta+\\log_2 x")) == "\\cos^{2}\\theta+\\log_{2}x")
    #expect(latex(read("\\sin h")) == "\\sin h", "not sinh")
    #expect(latex(read("\\arcsin\\sin\\cos x")) == "\\arcsin\\sin\\cos x")
    #expect(latex(read("\\sin' x")) == "\\sin'x")
    #expect(latex(read("\\mathrm{erf}(x)")) == "\\mathrm{erf}(x)" && latex(read("\\operatorname{erf}x")) == "\\mathrm{erf}x")
    #expect(read("\\limsup x").items[0].char?.style == .function)
}

@Test func escapedCharactersAndMathDelimiters() {
    #expect(text("\\{1,2\\}") == "{1,2}")
    #expect(text("50\\%\\#\\&\\_\\$") == "50%#&_$")
    #expect(text("$x^2$") == "x^(2)" && text("$$x$$") == "x" && text("\\(x\\)") == "x" && text("\\[x\\]") == "x")
    #expect(text("a\\ b") == "a b")
}

@Test func stylesAndLetters() {
    #expect(text("\\mathbb{R}\\mathbb{Z}\\mathbb{K}") == "\u{211D}\u{2124}\u{1D542}")
    let v = read("\\mathbf{v}\\boldsymbol{\\alpha}")
    #expect(v.items.map { $0.char?.style } == [.vectorMatrix, .vectorMatrix] && v.linearText == "vα")
    let t = read("\\text{if }x>0")
    #expect(t.items.prefix(3).allSatisfy { $0.char?.style == .text } && t.linearText == "if x>0", "the space stays")
    #expect(text("\\text{a_b 50\\% \\textbackslash{}}") == "a_b 50% \\")
}

@Test func marks() {
    #expect(read("\\vec{v}").items[0].char?.embellishments == [.rightArrow])
    #expect(read("\\hat x").items[0].char?.embellishments == [.hat])
    #expect(read("\\vec{\\mathbf{v}}").items == [.char(Char("v", style: .vectorMatrix, embellishments: [.rightArrow]))])
    #expect(read("x'").items[0].char?.embellishments == [.prime])
    #expect(read("f'''").items[0].char?.embellishments == [.triplePrime])
    #expect(read("0.\\bar{3}").items.last?.char?.embellishments == [.overBar])
    #expect(text("a\\ne b\\not=c\\not\\in d\\not\\subset e") == "a≠b≠c∉d⊄e")
    // More than one character: the template.
    #expect(read("\\vec{AB}").items[0].template?.kind == .accent(.overRightArrow))
    #expect(read("\\overline{x+1}").items[0].template?.kind == .bar(.over))
    #expect(read("\\bar{AB}").items[0].template?.kind == .bar(.over))
}

@Test func scriptsInARootIndexAndDegrees() {
    #expect(text("\\sqrt[n^2]{x}") == "root(n^(2))(x)")
    #expect(text("\\sqrt[{[n]}]{x}") == "root([n])(x)")
    #expect(text("90^\\circ") == "90°" && text("90^{\\circ}") == "90°")
    #expect(read("{}^{14}C").items[0].template?.kind == .leftSuperscript)
    #expect(read("x^{2}{}_{i}").items.map { $0.template?.kind } == [nil, .superscript, .subscript])
}

@Test func matricesAndPiles() throws {
    let m = try #require(read("\\begin{pmatrix}a&b\\\\c&d\\end{pmatrix}").items[0].template)
    #expect(m.kind == .parentheses && m.slots[0].items[0].template?.kind == .matrix(rows: 2, columns: 2))
    #expect(read("\\begin{matrix} a & b \\\\ c \\\\ \\end{matrix}").items[0].template?.kind == .matrix(rows: 2, columns: 2),
            "a short row is filled, \\\\ at the end is no row")
    let cases = try #require(read("\\begin{cases}x&x>0\\\\0&x\\le0\\end{cases}").items[0].template)
    #expect(cases.kind == .fence(open: "{", close: nil))
    let aligned = try #require(read("\\begin{aligned}x&=1\\\\y&=2\\end{aligned}").items[0].template)
    #expect(aligned.kind == .pile && aligned.alignment() == .equals && aligned.slots.map(\.linearText) == ["x=1", "y=2"])
    let lines = try #require(read("\\begin{array}{l|c}a&b\\\\[2pt]\\hline c&d\\end{array}").items[0].template)
    #expect(lines.kind == .matrix(rows: 2, columns: 2) && lines.columnLines == [.solid] && lines.rowLines == [.solid])
    #expect(lines.alignments == [.left, .center] && lines.slots[2].linearText == "c")
}

@Test func colors() {
    let red = EquationColor(red: 255, green: 0, blue: 0)
    #expect(read("{\\color[RGB]{255,0,0}x+1}y").items.map { $0.char?.color } == [red, red, red, nil])
}

/// Copy as LaTeX, then TeX entry: the same equation.
@Test func commonEquationsComeBackTheSame() {
    for tex in ["x=\\frac{-b\\pm\\sqrt{b^{2}-4ac}}{2a}", "\\sum\\limits_{i=1}^{n} i^{2}", "\\int\\nolimits_{0}^{\\infty} e^{-x}\\,dx",
                "\\lim_{x\\to0}\\frac{\\sin x}{x}=1", "\\left\\{x\\in\\mathbb{R}\\right\\}", "\\vec{\\mathbf{v}}\\cdot\\hat{n}",
                "\\begin{array}{r@{}l}x&{}=1\\\\y+1&{}=2\\end{array}", "{}_{6}^{14}C", "f''(x)",
                "\\left\\langle a\\middle|b\\right\\rangle", "\\text{if }x>0", "\\begin{matrix}a&b\\\\c&d\\end{matrix}"] {
        let first = read(tex)
        let written = latex(first)
        #expect(read(written) == first, "\(tex) -> \(written)")
        #expect(!first.items.contains { $0.char?.style == .text && $0.char?.scalar == "\\" }, "\(tex)")
    }
}

/// Every palette template with letters in its slots comes back as itself.
@Test(arguments: TemplateKind.allCases)
func everyTemplateComesBack(kind: TemplateKind) {
    let slots = (0..<kind.slotCount).map { Slot(text: ["ab", "cd", "ef", "gh"][$0 % 4]) }
    // A letter on both sides: a left script needs what comes after it.
    let e = Slot(items: [.char(Char("x")), .template(Template(kind, slots)), .char(Char("y"))])
    let back = read(latex(e))
    #expect(back.items[1].template?.kind == kind, "\(latex(e)) -> \(back.linearText)")
    if case .bigOperator = kind { // the operand is the first letter: its end is not in LaTeX
        #expect(TeXReader.tokenize(latex(back)) == TeXReader.tokenize(latex(e)))
    } else {
        #expect(back.linearText == e.linearText, "\(latex(e))")
    }
}

/// The deepest equation that the app can have comes back, for each template, in color. On the main thread, as
/// in the app: other threads have a small stack.
@MainActor
@Test func theDeepestEquationComesBack() {
    for kind in TemplateKind.allCases {
        var inner = Slot(text: "x")
        for level in 0..<EquationCodec.Limits.maxDepth {
            var slots = (0..<kind.slotCount).map { _ in Slot(text: "a") }
            slots[0] = inner
            var t = Template(kind, slots)
            if level % 2 == 0 { t.color = EquationColor(red: UInt8(level), green: 1, blue: 1) }
            inner = Slot(items: [.template(t)])
        }
        let written = latex(inner)
        #expect(TeXReader.tokenize(latex(read(written))) == TeXReader.tokenize(written), "\(kind)")
    }
}

/// Thousands of open groups: read up to a limit, no crash.
@MainActor
@Test func thousandsOfOpenGroupsDoNotCrash() {
    for part in ["{", "\\frac{", "\\left(", "\\begin{matrix}", "\\sqrt[", "\\vec", "{}^{", "\\sum", "x^", "{\\backprime}", "\\overset{a}{",
                 "\\mathbf{\\sum ", "\\underset{\\sim}{a"] {
        _ = read(String(repeating: part, count: 3_000))
    }
}

/// Any text gives items: no crash and no endless loop.
@Test func anyTextIsRead() {
    var seed: UInt64 = 7
    func random(_ n: Int) -> Int {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int(seed >> 33) % n
    }
    let parts = ["\\frac", "\\sqrt", "[", "]", "{", "}", "{}", "^", "_", "'", "\\left", "\\right", "\\middle", "(", ")", ".", "|", "\\sum",
                 "\\int", "\\limits", "x", "1", " ", "\\", "\\\\", "&", "\\alpha", "\\,", "e\u{301}", "\u{5E9}", "%", "$", "/",
                 "\\begin{matrix}", "\\end{matrix}", "\\begin{array}{r@{}l|c}", "\\end{array}", "\\hline", "\\color[RGB]{1,2,3}",
                 "\\color", "\\text{", "\\mathbf", "\\vec", "\\overset", "\\underset{\\sim}", "\\mathop", "{\\backprime}", "\\sin", "\\not",
                 "\\begin{", "\\hspace", "\\scriptscriptstyle"]
    for _ in 0..<20_000 {
        let tex = (0..<random(25)).map { _ in parts[random(parts.count)] }.joined()
        _ = LaTeXWriter.latex(Equation(root: read(tex)))
    }
    let wide = "\\begin{matrix}" + String(repeating: "&", count: 5_000) + String(repeating: "\\\\", count: 5_000) + "\\end{matrix}"
    #expect(read(wide).items[0].template!.slots.count <= 65 * 65, "larger than the insert takes")
}
