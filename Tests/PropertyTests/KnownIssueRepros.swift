// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
import MathCore
import MathLayout
import MathExport

// Minimal repros of property failures. While an issue is open its repro is wrapped in
// `withKnownIssue` (and KnownIssues.swift skips or marks the matching cases); the fix
// removes both, so the repro stays as a regression test.
// Crashes run in a child process (exit tests), so a trap fails only that test.

// MARK: #104 (fixed): spaces have no ink

@Test func spaceInRadicalDoesNotCrashLayout() async {
    await #expect(processExitsWith: .success) {
        var s = EditorState()
        s.apply(.insertTemplate(.squareRoot))                       // Cmd+R
        s.apply(.insertChar(Char(MathSpace.thin, style: .text)))    // Ctrl+Space
        _ = LinearLayout().layout(s.equation)
    }
}

@Test(arguments: [Char(" ", style: .text), Char(" "), Char(MathSpace.thin, style: .text), Char(MathSpace.zero, style: .text)])
func spaceOnlySlotsHaveFiniteLayout(space: Char) throws {
    let engine = LinearLayout()
    let s = Slot(items: [.char(space)])
    let cases: [Slot] = [
        s,
        Slot(items: [.char(space), .template(Template(.superscript, [Slot(text: "2")]))]),
        Slot(items: [.template(Template(.leftSubscript, [Slot(text: "2")])), .char(space)]),
        Slot(items: [.template(Template(.fraction, [s, Slot(text: "2")]))]),
        Slot(items: [.template(Template(.squareRoot, [s]))]),
        Slot(items: [.template(Template(.parentheses, [s]))]),
        Slot(items: [.template(Template(.box(.all), [s]))]),
    ]
    for slot in cases {
        let row = engine.layout(slot)
        #expect(row.width.isFinite && row.ascent.isFinite && row.descent.isFinite, "\(Equation(root: slot).json)")
        #expect(row.ascent >= 0 && row.descent >= 0)
        let pdf = try PDFWriter.make(Equation(root: slot), layout: engine)
        #expect(pdf.size.height < 1000, "\(Equation(root: slot).json)")
    }
}

// MARK: #105 (fixed): Vector-Matrix LaTeX joins control words

@Test func vectorMatrixLaTeXSeparatesControlWords() {
    let eq = Equation(root: Slot(items: [.char(Char("\u{3B1}", style: .vectorMatrix)), .char(Char("x", style: .vectorMatrix))]))
    #expect(LaTeXWriter.latex(eq) == "\\boldsymbol{\\alpha}\\mathbf{x}", "\\mathbf has no small Greek (#502)")
    let capital = Equation(root: Slot(items: [.char(Char("\u{393}", style: .vectorMatrix)), .char(Char("x", style: .vectorMatrix))]))
    #expect(LaTeXWriter.latex(capital) == "\\mathbf{\\Gamma x}")
    let in2 = Equation(root: Slot(items: [.char(Char("\u{2208}", style: .vectorMatrix)), .char(Char("A", style: .vectorMatrix))]))
    #expect(LaTeXWriter.latex(in2) == "\\boldsymbol{\\in}\\mathbf{A}")
    // No space where none is needed.
    let ab = Equation(root: Slot(items: [.char(Char("a", style: .vectorMatrix)), .char(Char("b", style: .vectorMatrix))]))
    #expect(LaTeXWriter.latex(ab) == "\\mathbf{ab}")
}

// MARK: #106 (fixed): Size menu on a pile of 3+ lines

@Test func sizeRoleOnThreeLinePileDoesNotCrash() async {
    await #expect(processExitsWith: .success) {
        var s = EditorState()
        s.insert(text: "a")
        s.apply(.newLine)       // Return: a pile of 2 lines
        s.apply(.newLine)       // Return: 3 lines
        s.selectAll()
        s.applySize(.role(.sub)) // Size > Subscript
    }
}

@Test func sizeRoleResizesEveryPileLine() throws {
    var s = EditorState()
    s.insert(text: "a")
    s.apply(.newLine)
    s.insert(text: "b")
    s.apply(.newLine)
    s.insert(text: "c")
    s.selectAll()
    let resized = s.applySize(.role(.sub))
    #expect(resized)
    let pile = try #require(s.equation.root.items.first?.template)
    #expect(pile.slots.count == 3)
    #expect(pile.slots.map(\.size) == [.sub, .sub, .sub])
}

// MARK: #73 (fixed): matrix rows x columns overflow

@Test func overflowingMatrixPayloadDoesNotCrash() async {
    await #expect(processExitsWith: .success) {
        let json = #"{"formatVersion":4,"root":{"size":"full","items":[{"template":{"kind":"matrix","rows":4611686018427387904,"columns":4,"slots":[]}}]}}"#
        _ = Payload.decode(Payload.prefix + json)
    }
}

// MARK: Checker self-tests: the property checks catch what they claim to

@Test func latexCheckerCatchesBadOutput() {
    #expect(latexProblems("\\frac{a}{b}", expectedAmpersands: 0) == nil)
    #expect(latexProblems("\\left(x\\right)", expectedAmpersands: 0) == nil)
    #expect(latexProblems("\\begin{matrix}a&b\\\\c&d\\end{matrix}", expectedAmpersands: 2) == nil)
    #expect(latexProblems("{a", expectedAmpersands: 0) != nil)
    #expect(latexProblems("a}", expectedAmpersands: 0) != nil)
    #expect(latexProblems("\\left(x", expectedAmpersands: 0) != nil)
    #expect(latexProblems("{\\left(x}\\right)", expectedAmpersands: 0) != nil)
    #expect(latexProblems("50%", expectedAmpersands: 0) != nil)
    #expect(latexProblems("a&b", expectedAmpersands: 0) != nil)
    #expect(latexProblems("\\alphax", expectedAmpersands: 0) != nil)
    #expect(latexProblems("\\left{x\\right}", expectedAmpersands: 0) != nil)
    #expect(latexProblems("\\in\u{211D}", expectedAmpersands: 0) != nil)
    #expect(latexProblems("\\in\\mathbb{R}", expectedAmpersands: 0) == nil)
}

@Test func xmlCheckerCatchesBadOutput() {
    #expect(XMLCheck.problem("<math><mi>x</mi></math>") == nil)
    #expect(XMLCheck.problem("<math><mo><</mo></math>") != nil)
    #expect(XMLCheck.problem("<math><mo>&</mo></math>") != nil)
    #expect(XMLCheck.problem("<math><mi>x</math>") != nil)
}

@Test func shrinkerFindsTheMinimalCase() {
    // A property that fails on any fraction: the shrinker keeps one empty fraction.
    var rng = SeededRNG(seed: 1)
    var eq = EquationGenerator().equation(&rng)
    eq.root.items.append(.template(Template(.fraction, [Slot(text: "ab"), Slot(text: "cd")])))
    let hasFraction: (Equation) -> Bool = { $0.allTemplates.contains { $0.kind == .fraction } }
    let min = Shrink.minimize(eq, hasFraction)
    #expect(min.root.items.count == 1)
    #expect(min.allTemplates.count == 1)
    #expect(min.allChars.isEmpty)
}
