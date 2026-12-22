// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
import MathCore
@testable import MathExport

// #219: Format > Inline Equation sets the MathML display mode.

@Test func inlineEquationSetsTheMathMLDisplay() {
    var eq = Equation(root: Slot(text: "x"))
    #expect(MathMLWriter.mathML(eq).contains("display=\"inline\""))
    eq.isInline = false
    #expect(MathMLWriter.mathML(eq).contains("display=\"block\""))
    #expect(MathMLWriter.mathML(eq, display: false).contains("display=\"inline\""), "an explicit mode wins")
}
