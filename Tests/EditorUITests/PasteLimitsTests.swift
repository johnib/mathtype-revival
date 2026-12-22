// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathExport
import Testing
@testable import EditorUI

/// Edit > Paste and edit again ignore oversize PDFs without parsing them (#73).

/// `pdf` grown past `PDFReader.maxBytes` with a comment after its end, then its trailer again.
private func hugePDF(_ pdf: Data) throws -> Data {
    let tail = try #require(pdf.range(of: Data("startxref".utf8), options: .backwards))
    let trailer = pdf[tail.lowerBound...]
    var out = pdf
    out.append(Data("\n%".utf8))
    out.append(Data(repeating: UInt8(ascii: " "), count: PDFReader.maxBytes))
    out.append(Data("\n".utf8))
    out.append(trailer)
    return out
}

@MainActor
private func view(_ name: String) -> EquationView {
    let v = EquationView(frame: .zero)
    // A name of its own: named pasteboards are shared by every process (#266).
    v.pasteboard = NSPasteboard(name: .init("MTRTests.\(name).\(UUID().uuidString)"))
    v.pasteboard.clearContents()
    return v
}

@MainActor
@Test(.noVisibleWindows) func pasteIgnoresAHugePDF() throws {
    let v = view(#function)
    defer { v.pasteboard.releaseGlobally() }
    let pdf = try hugePDF(PDFWriter.make(Equation(root: Slot(text: "x"))).data)
    v.pasteboard.setData(pdf, forType: .pdf)
    #expect(v.pasted == nil)
}

@MainActor
@Test(.noVisibleWindows, arguments: ["com.apple.apps.content-language.resource-0123abcd", "com.apple.iWork.TSPData.12"])
func editAgainIgnoresAHugePagesPDF(pagesType: String) throws {
    let v = view("\(#function).\(pagesType)")
    defer { v.pasteboard.releaseGlobally() }
    let pdf = try hugePDF(PDFWriter.make(Equation(root: Slot(text: "x"))).data)
    v.pasteboard.setData(pdf, forType: .init(pagesType))
    #expect(PagesSelection.equationPDF(on: v.pasteboard) == nil)
    #expect(v.pasted == nil)
}

/// Menu validation reads the pasteboard once per change, and again after it changes.
@MainActor
@Test(.noVisibleWindows) func pasteReadsThePasteboardOncePerChange() throws {
    let v = view(#function)
    defer { v.pasteboard.releaseGlobally() }
    let eq = Equation(root: Slot(text: "x"))
    v.pasteboard.setData(try PDFWriter.make(eq).data, forType: .pdf)
    #expect(v.pasted == .equation(eq))
    let count = v.pasteboard.changeCount
    #expect(v.pasteCache?.changeCount == count)
    #expect(v.pasted == .equation(eq))
    v.pasteboard.clearContents()
    v.pasteboard.setString("y", forType: .string)
    #expect(v.pasted == .text("y"))
    #expect(v.pasteCache?.changeCount == v.pasteboard.changeCount)
}

/// A template past the depth limit is refused (the view beeps), so the equation stays editable.
@MainActor
@Test(.noVisibleWindows) func viewRefusesATemplatePastTheDepthLimit() throws {
    let v = view(#function)
    defer { v.pasteboard.releaseGlobally() }
    for _ in 0..<EquationCodec.Limits.maxDepth { #expect(v.perform(.insertTemplate(.fraction))) }
    let before = v.state
    #expect(!v.perform(.insertTemplate(.fraction)))
    #expect(v.state == before)
    let data = try EquationCodec.encode(v.state.equation)
    #expect(try EquationCodec.decode(data) == v.state.equation)
}
