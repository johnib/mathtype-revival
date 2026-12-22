// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Testing
import MathCore
import MathLayout
@testable import MathExport

// #305: a superscript after the operand of a sum, integral or product belongs to the operand,
// so it sits at its base, not at the height of the operator.

private func path(_ steps: (Int, Int)...) -> SlotPath { SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }) }

@Test(arguments: [
    ("\\sum_{i=1}^{n} i^2", "i^(2)"),
    ("\\sum x^2", "x^(2)"),
    ("\\prod_{k=1}^{n} k^3", "k^(3)"),
    ("\\int_{0}^{1} x^2 dx", "x^(2)"),
    ("\\sum_i a_i^2", "a_(i)^(2)"),
])
func scriptsAfterTheOperandBelongToIt(tex: String, operand: String) throws {
    let items = TeXReader.items(tex)!
    let t = try #require(items.first?.template)
    #expect(t.slots[0].linearText == operand, "\(Slot(items: items).linearText)")
    #expect(!items.dropFirst().contains { $0.template?.kind.isScript == true }, "no script outside the operator")
}

/// The superscript of the operand sits as high above its base as after a fraction.
@Test func operandSuperscriptSitsAtItsBase() throws {
    let e = LinearLayout()
    let summed = e.layout(Slot(items: TeXReader.items("\\sum_{i=1}^{n} x^2")!))
    let base = try #require(summed.frame(for: path((0, 0))))
    let sup = try #require(summed.frame(for: path((0, 0), (1, 0))))
    let afterFraction = e.layout(Slot(items: TeXReader.items("\\frac{a}{b}x^2")!))
    let fracSup = try #require(afterFraction.frame(for: path((2, 0))))
    #expect(abs((sup.origin.y - base.origin.y) - fracSup.origin.y) < 0.01,
            "\(sup.origin.y - base.origin.y) vs \(fracSup.origin.y)")
}

/// Copy as LaTeX gives the same text as before the fix, so the round trip stays stable.
@Test(arguments: ["\\sum_{i=1}^{n} i^2", "\\int_{0}^{1} x^2 dx", "\\prod_{k=1}^{n} k^3", "\\sum x^2"])
func latexOfTheFixedStructureIsUnchanged(tex: String) throws {
    let fixed = Equation(root: Slot(items: TeXReader.items(tex)!))
    // The old structure: the script after the operator, outside its operand.
    var old = fixed.root.items
    var t = try #require(old[0].template)
    let script = try #require(t.slots[0].items.last)
    t.slots[0].items.removeLast()
    old[0] = .template(t)
    old.insert(script, at: 1)
    #expect(LaTeXWriter.latex(fixed) == LaTeXWriter.latex(Equation(root: Slot(items: old))))
    // And the text reads back to the fixed structure.
    #expect(TeXReader.items(LaTeXWriter.latex(fixed)) == fixed.root.items)
}
