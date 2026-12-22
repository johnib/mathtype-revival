// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore
import MathExport

/// The equation of the debug "Insert Test Equation" item: "x+1" through the real renderer.
public enum TestEquation {
    public static let equation = Equation(root: Slot(text: "x+1"))

    public static func make() throws -> EquationPDF { try PDFWriter.make(equation) }
}
