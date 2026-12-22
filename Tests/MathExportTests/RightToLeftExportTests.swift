// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import PDFKit
import Testing
import MathCore
import MathLayout
@testable import MathExport

// #512: right-to-left text in the exports.

private func pdfText(_ eq: Equation) throws -> String {
    let doc = try #require(PDFDocument(data: try PDFWriter.make(eq).data))
    return (doc.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
}
private func words(_ s: String) -> Equation {
    Equation(root: Slot(items: s.unicodeScalars.map { .char(Char($0, style: .text)) }))
}

@Test(.timeLimit(.minutes(1)), arguments: ["אבגד", "אב 12 גד", "אב, גד", "سلام", "بيت"])
func theTextOfThePDFIsInReadingOrder(s: String) throws {
    #expect(try pdfText(words(s)) == s)
}

@Test(.timeLimit(.minutes(1))) func theTextExportsKeepTheTypedOrder() {
    #expect(LaTeXWriter.latex(words("אב 12")).contains("\\text{אב 12}"))
    #expect(MathMLWriter.mathML(words("אב 12")).contains("אב"))
}
