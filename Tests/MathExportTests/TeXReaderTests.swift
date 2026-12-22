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

@Test func anUnknownTeXCommandIsAProblem() {
    #expect(TeXReader.problem(in: "\\foo{x}") == .unknownCommand("\\foo"))
    #expect(TeXReader.problem(in: "\\frac{\\foo}{\\bat}") == .unknownCommand("\\foo"), "the first one")
    #expect(TeXReader.problem(in: "\\left\\foo x\\right)") == .unknownCommand("\\foo"), "as a delimiter it is dropped")
    #expect(TeXReader.problem(in: "\\foo{x") == .notComplete, "complete it first")
}
