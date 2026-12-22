// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
import MathCore
import MathExport
import MathLayout

// #542: where TeX entry puts the parts of an aligned equation, in the layout of the editor.

/// The lines or cells of the aligned equation `tex`: the x of each insertion point, for each cell in slot order.
private func cells(_ tex: String) throws -> [[Double]] {
    let items = try #require(TeXReader.items(tex))
    #expect(TeXReader.problem(in: tex) == nil)
    // Copy as LaTeX, and TeX entry again: the same equation.
    #expect(TeXReader.items(LaTeXWriter.latex(Equation(root: Slot(items: items)))) == items, "\(tex)")
    return LinearLayout().layout(Slot(items: items)).slots.filter { $0.path.steps.count == 1 }.map(\.caretX)
}

@Test(.noVisibleWindows) func aLineStartsAtThePlaceOfItsAmpersand() throws {
    for name in ["aligned", "align", "align*", "split"] {
        let c = try cells("\\begin{\(name)} fgh &= a \\\\ &+ b \\\\ xy &+ c = d \\end{\(name)}")
        // Before the =, before the +, and before the second +, not its =.
        #expect(abs(c[1][0] - c[0][3]) < 0.01 && abs(c[2][2] - c[0][3]) < 0.01, "\(name): \(c)")
    }
    // No relation sign at all, a word, and a line with no &: it ends at the place of the others.
    let c = try cells("\\begin{aligned} \\frac{a}{b} &+ c \\\\ d &+ e \\\\ &\\text{for } x \\\\ y=z \\end{aligned}")
    #expect(abs(c[0][1] - c[1][1]) < 0.01 && abs(c[2][0] - c[1][1]) < 0.01 && abs(c[3].last! - c[1][1]) < 0.01, "\(c)")
}

/// The & at the start of each line, or no & at all: a left or a right side, with no mark in the lines.
@Test(.noVisibleWindows) func linesThatAreOneSide() throws {
    let left = try cells("\\begin{aligned} & a = b \\\\ & abc < d \\end{aligned}")
    #expect(left[0][0] == left[1][0])
    let right = try cells("\\begin{aligned} a = b \\\\ abc = de \\end{aligned}")
    #expect(abs(right[0].last! - right[1].last!) < 0.01 && right[0][0] > right[1][0])
    #expect(right[0].count == 4)
}

/// The = signs of the usual form are one under the other.
@Test(.noVisibleWindows) func theSignsAreUnderEachOther() throws {
    let slot = Slot(items: try #require(TeXReader.items("\\begin{aligned} a &= b \\\\ &= c \\\\ &\\le d \\end{aligned}")))
    let x = LinearLayout().layout(slot).runs.map(\.x)
    #expect(abs(x[1] - x[3]) < 0.01 && abs(x[1] - x[5]) < 0.01, "\(x)")
}

@Test(.noVisibleWindows) func thereIsNoGapInAPairOfAlign() throws {
    for name in ["align", "aligned", "align*"] {
        let c = try cells("\\begin{\(name)} x &= 1 & yy &= 2 \\\\ xx &+ 1 & y &= 2 & z &< 3 \\end{\(name)}")
        try #require(c.count == 6, "three pairs, two lines")
        // y and = 2 are one cell, so the = is directly after the y. In each column the & are at one place.
        #expect(abs(c[1][2] - c[4][1]) < 0.01 && abs(c[0][1] - c[3][2]) < 0.01, "\(name): \(c)")
        #expect(c[1][0] - c[0].last! > 5, "a gap between the pairs")
    }
}
