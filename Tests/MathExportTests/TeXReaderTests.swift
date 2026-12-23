// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
import MathCore
@testable import MathExport

// #249: a small TeX reader for TeX entry from the keyboard and pasted TeX.

private func read(_ s: String) -> Slot { Slot(items: TeXReader.items(s)!) }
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

/// #543: under and over, as TeX does in display style: \lim and the others of LaTeX with limits, and the braces.
@Test(arguments: ["lim", "max", "min", "sup", "inf", "limsup", "liminf", "det", "gcd", "Pr", "underbrace{abc}", "overbrace{abc}",
                  "underbracket{abc}", "mathop{ab}"])
func operatorsWithTheirScriptsUnderAndOver(_ name: String) {
    let tex = "\\" + name, base = read(tex).items
    for (scripts, kind) in [("_{x}", .limit(.under)), ("^{n}", .limit(.over)), ("_{x}^{n}", .limit(.overUnder)),
                            ("^n_x", .limit(.overUnder))] as [(String, TemplateKind)] {
        let s = read(tex + scripts + " f")
        #expect(s.items.first?.template?.kind == kind && s.items.count == 2, "\(tex + scripts)")
        #expect(s.items.first?.template?.slots.first?.items == base, "\(tex + scripts)")
        #expect(TeXReader.problem(in: tex + scripts + " f") == nil)
    }
    let both = read(tex + "_x^n").items.first?.template
    #expect(both?.slots.dropFirst().map(\.linearText) == ["x", "n"])
}

/// #544: the star says that the name takes limits; it is not the name.
@Test func operatornameWithAStar() {
    let s = read("\\operatorname*{argmax}_{x} f(x)")
    #expect(s.linearText == "(argmax)__(x)f(x)" && s.items.first?.template?.kind == .limit(.under))
    #expect(s.items.first?.template?.slots[0].items.allSatisfy { $0.char?.style == .function } == true, "upright")
    #expect(read("\\operatorname *{arg\\,min}^n_x").items.first?.template?.kind == .limit(.overUnder))
    #expect(text("\\operatorname*{argmax} f") == "argmaxf" && text("\\operatorname*{argmax}\\nolimits_x") == "argmax_(x)")
    #expect(TeXReader.problem(in: "\\operatorname*{argmax}_{x} f(x)") == nil && TeXReader.problem(in: "\\operatorname*") == .notComplete)
    #expect(latex(s) == "\\operatorname*{argmax}\\limits_{x}f(x)" && read(latex(s)) == s)
}

/// \log, \sin and the like have them at the side. \limits and \nolimits decide for each operator (#543).
@Test func limitsAndNolimitsDecide() {
    func kind(_ tex: String) -> TemplateKind? { read(tex).items.lazy.compactMap(\.template).first?.kind }
    for name in ["log", "sin", "arg", "dim", "hom", "operatorname{erf}", "mathrm{max}"] {
        #expect(kind("\\\(name)_x f") == .subscript && kind("\\\(name)^2 f") == .superscript, "\(name)")
    }
    #expect(kind("\\log\\limits_x") == .limit(.under) && kind("\\operatorname{erf}\\limits_x^n") == .limit(.overUnder))
    #expect(kind("\\lim\\limits_x") == .limit(.under) && kind("\\lim\\nolimits_x f") == .subscript)
    #expect(kind("\\underbrace{abc}\\nolimits_n") == .accent(.underBrace))
    #expect(kind("\\sum\\nolimits_x f") == .bigOperator(.sum, .sub) && kind("\\sum_x f") == .bigOperator(.sum, .under))
    #expect(kind("\\int\\limits_a^b f") == .bigOperator(.integral, .underOver) && kind("\\int_a^b f") == .bigOperator(.integral, .subSup))
    // One argument is \\lim alone, as in TeX: the script is on what is around it.
    #expect(read("\\bar\\lim_x").items.last?.template?.kind == .subscript)
    #expect(kind("{\\lim}_x") == .subscript, "a group is not an operator")
    // Not after an operator, or a second one: an error of TeX.
    for tex in ["x\\limits_a", "\\limits", "\\lim_x_y", "\\max_x^a^b"] { #expect(TeXReader.problem(in: tex) == .notComplete, "\(tex)") }
}

/// The place of the scripts of an operator stays, from Copy as LaTeX back to TeX entry (#543).
@Test(arguments: [("\\lim_{x\\to 0}f", "\\lim\\limits_{x\\to0}f"), ("\\lim\\nolimits_{x} f", "\\lim\\nolimits_{x}f"),
                  ("\\max^{n}_{x} f", "\\max\\limits_{x}^{n}f"), ("\\underbrace{abc}_{n}", "\\underbrace{abc}_{n}"),
                  ("\\overbrace{abc}\\nolimits^{2}", "\\overbrace{abc}\\nolimits^{2}"), ("\\log_{2}x", "\\log_{2}x"),
                  ("\\inf\\nolimits'_{x}f", "\\inf\\nolimits'_{x}f"), ("\\underset{x}{\\lim}^{2}", "\\underset{x}{\\lim}^{2}")])
func theScriptsOfAnOperatorKeepTheirPlace(_ tex: String, _ written: String) {
    #expect(latex(read(tex)) == written)
    #expect(read(written) == read(tex))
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
    #expect(TeXReader.items("\\frac{a}")?.isEmpty == false, "a missing argument is an empty slot, not a failure")
}

@Test func looksLikeTeX() {
    #expect(TeXReader.looksLikeTeX("\\frac{a}{b}") && TeXReader.looksLikeTeX("x^2"))
    #expect(!TeXReader.looksLikeTeX("x+1") && !TeXReader.looksLikeTeX("hello"))
}

// #510: the parser calls itself for each level. On the main thread, as in the app: the 512 KB stack of
// another thread takes about 75 levels in a debug build.

@MainActor
@Test(arguments: ["{", "\\sqrt{", "\\sqrt", "\\sum", "\\frac", "x^{", "x_", "^", "\\left(", "\\sqrt[", "\\sum_{", "\\sum^"])
func teXThatIsTooDeepIsRefused(_ level: String) {
    // x_x_x_ and ^^^ are scripts of one row, not levels.
    let isDeep = level != "x_" && level != "^"
    #expect((TeXReader.items(String(repeating: level, count: 100_000)) == nil) == isDeep)
}

/// What an equation can hold is read, with braces that are not necessary.
@MainActor
@Test func teXAtTheDepthLimitOfAnEquationIsRead() {
    let n = EquationCodec.Limits.maxDepth
    for (open, close) in [("\\sqrt{", "}"), ("\\sqrt{{", "}}"), ("\\frac{{", "}}{b}"), ("x^{{", "}}"), ("\\left({", "}\\right)")] {
        let tex = String(repeating: open, count: n) + "x" + String(repeating: close, count: n)
        let items = TeXReader.items(tex)
        #expect(items.map { EquationCodec.fits(Equation(root: Slot(items: $0))) } == true, "\(open)")
    }
    // A wide text has no limit here.
    #expect(TeXReader.items(String(repeating: "{x}", count: 5_000))?.count == 5_000)
}

// #499: what the reader would drop or keep as plain text.

@Test(arguments: ["\\frac{a}{b}", "\\frac12", "\\frac{}{}", "\\sqrt[3]{x}", "\\left(\\frac{a}{b}\\right.", "\\sum_{i=1}^{n} i",
                  "\\sum", "x_a^b", "\\alpha+2", "\\int\\limits_0^1 x", "\\left|x\\right|", "\\quad"])
func completeTeXHasNoProblem(_ tex: String) {
    #expect(TeXReader.problem(in: tex) == nil)
}

@Test(arguments: ["\\", "x\\", "\\frac{a", "\\frac{a}", "\\frac", "{\\frac a}", "x^", "x^{2", "\\sqrt", "\\sqrt[3", "\\sqrt[3]",
                  "\\left(x", "\\left", "\\left(x\\right", "x\\right)", "a}", "x^a^b", "\\sum_a_b x", "\\sum_"])
func incompleteTeXIsAProblem(_ tex: String) {
    #expect(TeXReader.problem(in: tex) == .notComplete)
}

/// #550: braces close the script, so the group can take one more. The same script two times on one base is an error of TeX.
@Test(arguments: ["{x^2}^3", "{e^{x}}^{2}+1", "{x_1}_2", "{x_a^b}^c", "{{x^2}}^3", "\\mathrm{m^2}^3", "\\mathbf{x^{2}}^{T}", "{x^2}^3_4"])
func aScriptOnAGroupThatEndsInAScriptIsComplete(_ tex: String) {
    #expect(TeXReader.problem(in: tex) == nil)
}

@Test(arguments: ["x^2^3", "x_1_2", "{x}^2^3", "{x^2}^3^4", "{x^2^3}", "x_a^b_c", "{}^2^3", "\\sum x^2^3"])
func theSameScriptTwoTimesOnOneBaseIsNotComplete(_ tex: String) {
    #expect(TeXReader.problem(in: tex) == .notComplete)
}

@Test func anUnknownTeXCommandIsAProblem() {
    #expect(TeXReader.problem(in: "\\foo{x}") == .unknownCommand("\\foo"))
    #expect(TeXReader.problem(in: "\\frac{\\foo}{\\bat}") == .unknownCommand("\\foo"), "the first one")
    #expect(TeXReader.problem(in: "\\left\\foo x\\right)") == .unknownCommand("\\foo"), "as a delimiter it is dropped")
    #expect(TeXReader.problem(in: "\\foo{x") == .notComplete, "complete it first")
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

/// #545: in TeX with one line, typed or pasted, a % is a percent sign: nothing after it gets lost.
@Test func aPercentSignInOneLine() {
    #expect(text("50% of x") == "50%ofx" && text("\\frac{50%}{2}") == "(50%)/(2)" && text("\\text{100% of $x$}") == "100% of x")
    #expect(text("50\\% of x") == text("50% of x"))
    // The new line at the end of a copied line, and one before it, make no second line.
    for tex in ["50% of x\n", "50% of x\r\n", " \n50% of x\n\n"] { #expect(text(tex) == "50%ofx", "\(tex)") }
    for tex in ["50% of x", "50% of x\n", "\\text{100%}"] { #expect(TeXReader.problem(in: tex) == nil, "\(tex)") }
    #expect(!TeXReader.hasLines("") && !TeXReader.hasLines("\n") && !TeXReader.hasLines("a\n") && !TeXReader.hasLines("\na"))
    #expect(TeXReader.hasLines("a\nb") && TeXReader.hasLines("\na\u{2028}b\n"))
}

/// #545: in TeX with more lines, a % and what follows it on the line, and the spaces that start the next line, are not
/// in the equation.
@Test func commentsAreDropped() {
    #expect(text("a+b % the sum\n+c") == "a+b+c" && text("a+b % the sum\r\n+c") == "a+b+c")
    #expect(text("a\n+b % \\frac{1}{2") == "a+b" && TeXReader.problem(in: "a\n+b % \\frac{1}{2") == nil, "in the last line")
    #expect(text("%\n\\frac% numerator\n  {a}{b}") == "(a)/(b)")
    #expect(text("50\\% of\nx") == "50%ofx" && text("\\text{50\\% of\n x}") == "50% of\n x")
    #expect(text("\\text{for % x\n   all}") == "for all" && TeXReader.problem(in: "a\n\\text{100%}") == .notComplete)
    // In a row space: the comment takes the new line away, but not a space before it.
    #expect(rows("\\begin{matrix}a\\\\% c\n [2pt]b\\end{matrix}") == [["a"], ["b"]])
    #expect(rows("\\begin{matrix}a\\\\ % c\n [2pt]b\\end{matrix}") == [["a"], ["[2pt]b"]])
}

/// #545: ~ is the space of `\ `.
@Test func aTieIsASpace() {
    #expect(read("a~b") == read("a\\ b") && read("\\text{a~b}") == read("\\text{a b}"))
    #expect(text("25~^{\\circ}\\mathrm{C}") == "25 °C")
    #expect(text("a\\sim b") == "a\u{223C}b" && latex(read("\\text{\\textasciitilde{}}")) == "\\text{\\textasciitilde{}}")
}

/// #545: $...$ and \(...\) in \text are math.
@Test func mathInText() {
    for tex in ["\\text{if $x > 0$, then}", "\\text{if \\(x > 0\\), then}", "\\mbox{if $x > 0$, then}"] {
        let s = read(tex)
        #expect(s == read("\\text{if }x>0\\text{, then}"), "\(tex)")
        #expect(TeXReader.problem(in: tex) == nil && read(latex(s)) == s)
    }
    #expect(read("\\text{$\\frac{a}{b}$ and $x_i$}").items.compactMap(\.template?.kind) == [.fraction, .subscript])
    #expect(text("\\text{a $b \\text{ c $d e$ f}$ g}") == "a b c de f g", "text in the math in text")
    #expect(text("\\text{\\$5}") == "$5")
    for tex in ["\\text{if $x > 0}", "\\text{a $x} b$", "\\text{a \\(x$ b}", "\\mathrm{if $x$}"] {
        #expect(TeXReader.problem(in: tex) == .notComplete, "\(tex)")
    }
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

/// #595: cases has a second column only when a row has an &. One column is lines, as Return makes them in a brace.
@Test func casesWithOneColumnHasNoSecondOne() throws {
    let one = read("\\begin{cases} x>0 \\\\ y>0 \\end{cases}")
    let brace = try #require(one.items.first?.template), lines = try #require(brace.slots[0].items.first?.template)
    #expect(one.items.count == 1 && brace.kind == .fence(open: "{", close: nil) && brace.slots[0].items.count == 1)
    #expect(lines.kind == .pile && lines.alignment() == .left && lines.slots.map(\.linearText) == ["x>0", "y>0"])
    #expect(rows("\\begin{cases} x \\end{cases}") == [["x"]])
    // With an &, also in one row only, or with nothing after it: two columns at the left.
    for (tex, cells) in [("x&x>0\\\\0&y", [["x", "x>0"], ["0", "y"]]), ("x\\\\0&y", [["x", ""], ["0", "y"]]), ("x&\\\\y&", [["x", ""], ["y", ""]])] {
        let slot = read("\\begin{cases}\(tex)\\end{cases}")
        #expect(rows("\\begin{cases}\(tex)\\end{cases}") == cells)
        #expect(slot.items[0].template?.slots[0].items[0].template?.alignments == [.left, .left])
    }
    // Copy as LaTeX and back.
    for tex in ["x>0\\\\y>0", "x&x>0\\\\0&y", "x&\\\\y&"] {
        let slot = read("\\begin{cases}\(tex)\\end{cases}")
        #expect(read(LaTeXWriter.latex(Equation(root: slot))) == slot, "\(tex)")
    }
}

/// #622: a binomial is two centered lines in parentheses, and Copy as LaTeX writes it back.
@Test func binomials() throws {
    func binomial(_ n: String, _ k: String) -> Item {
        .template(Template(.parentheses, [Slot(items: [.template(Template(.pile, [Slot(text: n), Slot(text: k)], alignments: [.center]))])]))
    }
    for name in ["binom", "dbinom", "tbinom"] {
        #expect(read("\\\(name){n}{k}").items == [binomial("n", "k")], "\(name)")
        #expect(TeXReader.problem(in: "\\\(name){n}{k}") == nil && TeXReader.problem(in: "\\\(name){n}") == .notComplete)
    }
    #expect(read("\\binom nk p^{k}").items.first == binomial("n", "k"))
    for tex in ["\\binom{n}{k}", "\\binom{n}{k}p^{k}(1-p)^{n-k}", "\\binom{\\binom{a}{b}}{\\frac{1}{2}}^{2}", "x^{\\binom{n}{2}}", "\\binom{}{}",
                "{\\color[RGB]{255,0,0}\\binom{n}{k}}"] {
        let slot = read(tex), latex = LaTeXWriter.latex(slot)
        if !tex.contains("color") { #expect(latex == tex) }
        #expect(latex.contains("\\binom") && read(latex) == slot, "\(latex)")
    }
    // Other lines in parentheses stay: at the left, as Return makes them, three of them, on the top line, in brackets,
    // and with something beside them.
    let lines = Template(.pile, [Slot(text: "a"), Slot(text: "b")], alignments: [.center])
    var left = lines, three = lines, top = lines, red = lines
    left.alignments = []
    three.slots.append(Slot(text: "c"))
    top.verticalAlignment = .top
    red.color = EquationColor(red: 255, green: 0, blue: 0)
    for (kind, items) in [(TemplateKind.parentheses, [Item.template(left)]), (.parentheses, [.template(three)]), (.parentheses, [.template(top)]),
                          (.parentheses, [.template(red)]), (.brackets, [.template(lines)]), (.parentheses, [.template(lines), .char(Char("x"))])] {
        let slot = Slot(items: [.template(Template(kind, [Slot(items: items)]))]), latex = LaTeXWriter.latex(slot)
        #expect(!latex.contains("binom"), "\(latex)")
    }
    // Not measured in the Pages dialog: there it stays as it was.
    let pages = PagesLaTeX.make(Equation(root: read("\\binom{n}{k}")))
    #expect(pages.latex == "\\left(\\begin{matrix}n\\\\k\\end{matrix}\\right)" && pages.unsupported.isEmpty)
}

/// The lines of an environment, each with its cells.
private func rows(_ tex: String) -> [[String]] {
    func table(_ s: Slot) -> Template? {
        for t in s.items.compactMap(\.template) {
            switch t.kind {
            case .matrix, .pile: return t
            default: if let inner = t.slots.lazy.compactMap(table).first { return inner }
            }
        }
        return nil
    }
    guard let t = table(read(tex)) else { return [] }
    var columns = 1
    if case .matrix(_, let c) = t.kind { columns = c }
    let cells = t.slots.map(\.linearText)
    return stride(from: 0, to: cells.count, by: columns).map { Array(cells[$0..<($0 + columns)]) }
}

/// #541: in the environments of amsmath a `[` after a space or a new line is content of the row.
@Test func aRowOfAmsmathCanStartWithABracket() {
    #expect(rows("\\begin{cases} x>0 \\\\\n[0,1] \\end{cases}") == [["x>0"], ["[0,1]"]])
    #expect(rows("\\begin{pmatrix} a & b \\\\ [c] & d \\end{pmatrix}") == [["a", "b"], ["[c]", "d"]])
    for name in ["aligned", "align*", "split", "gathered", "matrix", "bmatrix", "smallmatrix"] {
        let start = "\\begin{\(name)}a", end = "b\\end{\(name)}"
        #expect(rows(start + "\\\\ [2pt]" + end) == [["a"], ["[2pt]b"]], "\(name)")
        #expect(rows(start + "\\\\* \n[2pt]" + end) == [["a"], ["[2pt]b"]], "\(name)")
        #expect(rows(start + "\\\\[2pt]" + end) == [["a"], ["b"]] && rows(start + "\\\\*[2pt] " + end) == [["a"], ["b"]], "\(name)")
    }
    // The star: amsmath reads it after a space, but not in cases and the matrices.
    #expect(rows("\\begin{aligned}a\\\\ *b\\end{aligned}") == [["a"], ["b"]])
    #expect(rows("\\begin{matrix}a\\\\ *b\\end{matrix}") == [["a"], ["*b"]] && rows("\\begin{matrix}a\\\\*b\\end{matrix}") == [["a"], ["b"]])
}

/// The array of LaTeX goes over the space (#541). A bracket that is no length is content everywhere: it was lost.
@Test func theRowSpaceOfAnArray() {
    #expect(rows("\\begin{array}{c}a\\\\ [2pt] b\\end{array}") == [["a"], ["b"]])
    #expect(rows("\\begin{array}{c}a\\\\ [0,1]\\end{array}") == [["a"], ["[0,1]"]])
    for length in ["2pt", "-2pt", ".5em", "1,5 ex", "\\jot", "-0.5\\baselineskip", "2 pt plus 1fil", "1.5 true cm"] {
        #expect(rows("\\begin{array}{c}a\\\\[\(length)]b\\end{array}") == [["a"], ["b"]], "\(length)")
    }
    for content in ["c", "0,1", "2", "p", "em", "\\alpha", "2x"] {
        #expect(rows("\\begin{matrix}a\\\\[\(content)]b\\end{matrix}") == [["a"], ["[" + text(content) + "]b"]], "\(content)")
    }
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

/// Too deep for the reader (#510), with the commands of #514. It is not "not complete": the message to the
/// user is that the equation has no room.
@MainActor
@Test(arguments: [("\\begin{matrix}", "\\end{matrix}"), ("\\vec", "x"), ("\\cfrac[l]{", "}{b}"), ("\\pmod{", "}"), ("\\mathcal{", "}"), ("{}^{", "}"), ("{\\backprime}", "x"), ("\\overset{a}{", "}"),
                  ("\\mathbf{\\sum ", "}"), ("\\underset{\\sim}{a", "}"), ("{a}/{", "}"), ("\\left\\langle a\\middle|", "\\right\\rangle"), ("\\text{$", "$}")])
func newCommandsThatAreTooDeepAreRefused(_ open: String, _ close: String) {
    let tex = String(repeating: open, count: 3_000) + (close == "x" ? "x" : String(repeating: close, count: 3_000))
    #expect(TeXReader.items(tex) == nil)
    #expect(TeXReader.problem(in: tex) == nil)
}

/// #499 with the commands of #514: complete ones have no problem, and what is missing or not known is found.
@Test(arguments: ["\\sin x", "\\{1\\}", "50\\%", "$x^2$", "\\text{if }x", "\\vec{v}", "\\hat x", "\\overline{x}", "\\mathbb{R}", "\\mathbf{v}",
                  "\\begin{pmatrix}a&b\\\\c&d\\end{pmatrix}", "\\begin{array}{l|r}a&b\\\\[2pt]\\hline c\\end{array}", "\\left<x\\middle|y\\right>",
                  "\\color[RGB]{1,2,3}x", "\\operatorname{erf}x", "\\not=", "{}^{14}C", "x^2{}^3", "\\underset{a}{b}", "\\hspace{1pt}", "\\sum\\limits_a^b x^2",
                  "\\xrightarrow[a]{b}", "90^\\circ", "f'", "\\text{\\textbackslash{}\\{}", "{\\backprime}x", "\\!x", "\\displaystyle x"])
func completeTeXOfTheNewCommandsHasNoProblem(_ tex: String) {
    #expect(TeXReader.problem(in: tex) == nil)
}

@Test(arguments: ["\\vec", "\\vec{v", "\\text{if ", "\\text{a{b}", "\\text", "\\mathbf", "\\begin{matrix}a&b", "\\begin{matrix}a\\end", "\\begin{array}a\\end{array}",
                  "a\\end{matrix}", "\\begin", "\\left(x\\middle|", "\\middle|x", "\\overset{a}", "\\color[RGB]{1,2", "\\xrightarrow[a", "x_a_b", "x_a^b^c",
                  "\\int\\limits_0^1_2 x", "\\hspace", "\\mathop"])
func incompleteTeXOfTheNewCommandsIsAProblem(_ tex: String) {
    #expect(TeXReader.problem(in: tex) == .notComplete)
}

/// amssymb has only the capitals: the others were plain characters, with no message.
@Test func aCharacterWithNoDoubleStruckFormIsNotKnown() {
    for tex in ["\\mathbb{1}", "\\mathbb 1", "\\mathbb{R1}", "\\mathbb{k}", "\\mathbb{\\Gamma}", "\\mathbb{\\sin}"] {
        #expect(TeXReader.problem(in: tex) == .unknownCommand("\\mathbb"), "\(tex)")
    }
    #expect(text("\\mathbb{1}_A") == "\\mathbb1_(A)", "its text, as for other unknown commands")
    for tex in ["\\mathbb{R}", "\\mathbb R^n", "\\mathbb{RP}^n", "\\mathbb {E} [X]", "\\mathbb{R^n}", "\\mathbb{A\\,B}"] {
        #expect(TeXReader.problem(in: tex) == nil, "\(tex)")
    }
}

@Test func whatIsStillNotKnownIsAProblem() {
    #expect(TeXReader.problem(in: "\\begin{tikzpicture}x\\end{tikzpicture}") == .unknownCommand("\\begin"))
    #expect(TeXReader.problem(in: "\\text{a \\foo}") == .unknownCommand("\\foo"), "in text too")
    #expect(TeXReader.problem(in: "{\\color[rgb]{1,0,0}x}") == .unknownColor("1,0,0"), "of the models only RGB")
    #expect(TeXReader.problem(in: "\\mathsf{L}") == .unknownCommand("\\mathsf"))
}

@Test(arguments: [("black", 0, 0, 0), ("white", 255, 255, 255), ("red", 255, 0, 0), ("green", 0, 255, 0), ("blue", 0, 0, 255),
                  ("cyan", 0, 255, 255), ("magenta", 255, 0, 255), ("yellow", 255, 255, 0)] as [(String, UInt8, UInt8, UInt8)])
func theStandardColorsOfLaTeXAreKnown(_ name: String, _ r: UInt8, _ g: UInt8, _ b: UInt8) {
    let tex = "a{\\color{\(name)}\\frac{x}{2}}"
    #expect(TeXReader.problem(in: tex) == nil)
    #expect(read(tex) == read("a{\\color[RGB]{\(r),\(g),\(b)}\\frac{x}{2}}"))
}

@Test(arguments: [("\\color{purple}x", "purple"), ("\\foo{\\color{red!50}x}", "red!50"), ("\\color[HTML]{FF0000}x", "FF0000"),
                  ("\\color[RGB]{300,0,0}x", "300,0,0")])
func aColorThatIsNotKnownIsAProblem(_ tex: String, _ name: String) {
    #expect(TeXReader.problem(in: tex) == .unknownColor(name))
    #expect(TeXReader.problem(in: "\\color{}x") == .notComplete)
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
                 "\\begin{", "\\hspace", "\\scriptscriptstyle", "~", "\n", "\\(", "\\)", "\\lim", "\\begin{align}", "\\end{align}", "[2pt]",
                 "\\operatorname*"]
    for _ in 0..<20_000 {
        let tex = (0..<random(25)).map { _ in parts[random(parts.count)] }.joined()
        _ = LaTeXWriter.latex(Equation(root: Slot(items: TeXReader.items(tex) ?? [])))
    }
    let wide = "\\begin{matrix}" + String(repeating: "&", count: 5_000) + String(repeating: "\\\\", count: 5_000) + "\\end{matrix}"
    #expect(read(wide).items[0].template!.slots.count <= 65 * 65, "larger than the insert takes")
}

/// #649: what pasted text from a paper has often.
@Test func commandsOfPapersAreRead() {
    func latex(_ tex: String) -> String? { TeXReader.items(tex).map { LaTeXWriter.latex(Equation(root: Slot(items: $0))) } }
    let same = [("\\cfrac{1}{1+\\cfrac{1}{x}}", "\\frac{1}{1+\\frac{1}{x}}"), ("\\cfrac[l]{1}{x}", "\\frac{1}{x}"),
                ("a\\equiv b\\pmod{n}", "a\\equiv b\\quad(\\mathrm{mod}\\,n)"), ("a\\equiv b\\pmod n", "a\\equiv b\\quad(\\mathrm{mod}\\,n)"),
                ("\\begin{equation} E=mc^2 \\label{eq:1} \\end{equation}", "E=mc^{2}"), ("\\begin{equation*}x\\end{equation*}", "x"),
                ("\\begin{displaymath}x\\end{displaymath}y", "xy"), ("\\begin{math}x\\end{math}", "x"),
                ("\\begin{equation}\\begin{aligned}a&=b\\\\c&=d\\end{aligned}\\end{equation}", "\\begin{array}{r@{}l}a&{}=b\\\\c&{}=d\\end{array}"),
                ("\\begin{align}a&=b\\nonumber\\\\c&=d\\label{e}\\end{align}", "\\begin{array}{r@{}l}a&{}=b\\\\c&{}=d\\end{array}"),
                ("x\\notag", "x"), ("\\mathcal{L}\\{f\\}", "\\mathcal{L}\\{f\\}"), ("\\mathcal O(n)", "\\mathcal{O}(n)")]
    for (tex, wanted) in same {
        #expect(latex(tex) == latex(wanted), "\(tex)")
        #expect(TeXReader.problem(in: tex) == nil, "\(tex)")
    }
    #expect(latex("\\mathcal{L}") == "\\mathcal{L}" && latex("\\mathcal{ABEFHILMRZ}")?.contains("text") == false)
    #expect(text("\\mathcal{L}\\mathcal{A}") == "\u{2112}\u{1D49C}")
    #expect(TeXReader.problem(in: "\\mathcal{a}") == .unknownCommand("\\mathcal"), "no such small letters")
    #expect(TeXReader.problem(in: "x\\end{equation}") == .notComplete && TeXReader.problem(in: "\\begin{equation}x") == .notComplete)
}
