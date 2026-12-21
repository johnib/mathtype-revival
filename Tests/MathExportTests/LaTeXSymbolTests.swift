import Testing
import MathCore
@testable import MathExport

private func latex(_ items: [Item]) -> String { LaTeXWriter.latex(Equation(root: Slot(items: items))) }

// MARK: #118: blackboard bold and other palette symbols

@Test func blackboardBoldLettersUseMathbb() {
    for (s, l) in [("ℝ", "R"), ("ℤ", "Z"), ("ℂ", "C"), ("ℚ", "Q"), ("ℕ", "N")] as [(Unicode.Scalar, String)] {
        #expect(latex([.char(Char(s, style: .extraMath))]) == "\\mathbb{\(l)}")
    }
}

@Test func xiInRealsIsValidLaTeX() {
    // The issue's formula tail: ξ ∈ ℝ (∈ from the small bar, ℝ from the palette).
    let items: [Item] = [.char(Char("\u{3BE}", style: .lcGreek)), .char(Char("∈")), .char(Char("ℝ", style: .extraMath))]
    #expect(latex(items) == "\\xi\\in\\mathbb{R}")
}

/// Every character of the symbol palettes writes ASCII LaTeX (pdfLaTeX takes no raw Unicode).
@Test(arguments: ["∂", "℘", "ℑ", "ℜ", "ℵ", "ℝ", "ℤ", "ℂ", "ℚ", "ℕ", "∞", "ℏ", "ℓ", "†", "∆", "∇", "℧", "◊",
                  "∐", "∡", "∢", "⊥", "∥", "△", "□", "○", "∴", "∵", "∃", "∀", "¬", "∧", "∨", "⊄", "∅",
                  "≺", "≻", "≃", "≐", "↕", "⇕", "⇑", "⇓", "↦", "↗", "↙", "↘", "↖", "⇄", "⇌", "⊙", "∓",
                  "⟨", "⟩", "⋮", "⋱"] as [Unicode.Scalar])
func paletteSymbolsWriteASCII(_ s: Unicode.Scalar) {
    let out = latex([.char(Char(s))])
    let ascii = out.unicodeScalars.allSatisfy { $0.isASCII }
    #expect(ascii, "\(s): \(out)")
}

/// A Unicode letter with no command still gets a space after a control word (XeLaTeX reads
/// `\in𝔸` as one undefined command).
@Test func unicodeLetterAfterAControlWordIsSeparated() {
    #expect(latex([.char(Char("∈")), .char(Char("\u{1D538}"))]) == "\\in \u{1D538}")
}

// MARK: #121: matrix column alignment

@Test func alignedMatrixColumnsWriteAnArray() {
    // The issue's |x| cases: left brace, 2 x 2, first column left aligned.
    let cells = ["x,", "if", "-x,", "if"].map { Slot(text: $0) }
    let m = Template(.matrix(rows: 2, columns: 2), cells, alignments: [.left, .center])
    let brace = Template(.fence(open: "{", close: nil), [Slot(items: [.template(m)])])
    #expect(latex([.template(brace)]) == "\\left\\{\\begin{array}{lc}x,&if\\\\-x,&if\\end{array}\\right.")
}

@Test func centeredMatrixStaysMatrix() {
    let m = Template(.matrix(rows: 1, columns: 2), [Slot(text: "a"), Slot(text: "b")])
    #expect(latex([.template(m)]) == "\\begin{matrix}a&b\\end{matrix}")
    let explicit = Template(.matrix(rows: 1, columns: 2), [Slot(text: "a"), Slot(text: "b")], alignments: [.center, .center])
    #expect(latex([.template(explicit)]) == "\\begin{matrix}a&b\\end{matrix}")
}

@Test func pileAlignmentIsKept() {
    let lines = [Slot(text: "a"), Slot(text: "bb")]
    #expect(latex([.template(Template(.pile, lines))]) == "\\begin{array}{l}a\\\\bb\\end{array}")
    #expect(latex([.template(Template(.pile, lines, alignments: [.right]))]) == "\\begin{array}{r}a\\\\bb\\end{array}")
}
