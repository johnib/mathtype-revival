import Foundation
import Testing
import MathCore
import MathLayout
import MathExport

// Minimal repros of the property failures, one per open issue. Each is a known issue
// until its fix lands: then `withKnownIssue` reports "known issue was not recorded",
// so the fix must remove the wrapper (and the matching entry in KnownIssues.swift).
// Crashes run in a child process (exit tests), so a trap fails only that test.

// MARK: #104: spaces have no ink

@Test func spaceInRadicalDoesNotCrashLayout() async {
    await withKnownIssue("#104: space glyphs have no ink; a radical around one traps") {
        await #expect(processExitsWith: .success) {
            var s = EditorState()
            s.apply(.insertTemplate(.squareRoot))                       // Cmd+R
            s.apply(.insertChar(Char(MathSpace.thin, style: .text)))    // Ctrl+Space
            _ = LinearLayout().layout(s.equation)
        }
    }
}

@Test func spaceOnlySlotHasFiniteLayout() {
    withKnownIssue("#104: space glyphs have no ink; layout sizes go infinite") {
        // A Text-style space as the base of a superscript.
        let sup = LinearLayout().layout(Slot(items: [.char(Char(" ", style: .text)), .template(Template(.superscript, [Slot(text: "2")]))]))
        #expect(sup.ascent.isFinite)
    }
}

// MARK: #105: Vector-Matrix LaTeX joins control words

@Test func vectorMatrixLaTeXSeparatesControlWords() {
    withKnownIssue("#105: \\mathbf{\\alphax}") {
        let eq = Equation(root: Slot(items: [.char(Char("\u{3B1}", style: .vectorMatrix)), .char(Char("x", style: .vectorMatrix))]))
        #expect(LaTeXWriter.latex(eq) == "\\mathbf{\\alpha x}")
    }
}

// MARK: #106: Size menu on a pile of 3+ lines

@Test func sizeRoleOnThreeLinePileDoesNotCrash() async {
    await withKnownIssue("#106: applySize indexes past slotSizes(in:) for piles") {
        await #expect(processExitsWith: .success) {
            var s = EditorState()
            s.insert(text: "a")
            s.apply(.newLine)       // Return: a pile of 2 lines
            s.apply(.newLine)       // Return: 3 lines
            s.selectAll()
            s.applySize(.role(.sub)) // Size > Subscript
        }
    }
}

// MARK: #73: matrix rows x columns overflow

@Test func overflowingMatrixPayloadDoesNotCrash() async {
    await withKnownIssue("#73: matrix rows x columns overflow traps on decode") {
        await #expect(processExitsWith: .success) {
            let json = #"{"formatVersion":4,"root":{"size":"full","items":[{"template":{"kind":"matrix","rows":4611686018427387904,"columns":4,"slots":[]}}]}}"#
            _ = Payload.decode(Payload.prefix + json)
        }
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
