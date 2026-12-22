// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import EditorUI
import MathCore
import MathExport
import Testing
@testable import PagesBridge

private func uniquePasteboard() -> NSPasteboard {
    NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
}

private let resourceType = NSPasteboard.PasteboardType("com.apple.apps.content-language.resource-0123abcd")
private let tspType = NSPasteboard.PasteboardType("com.apple.iWork.TSPData.12")

@Test func candidateTypesAreOnlyPagesOriginals() {
    let types: [NSPasteboard.PasteboardType] = [.pdf, .string, tspType, resourceType, .rtfd]
    #expect(PagesSelection.candidateTypes(types) == [tspType, resourceType])
}

/// Our own Edit > Copy (RTFD + PDF with the payload) is not a Pages selection (#35).
@MainActor
@Test func ourOwnClipboardIsNotAPagesSelection() throws {
    let pb = uniquePasteboard()
    defer { pb.releaseGlobally() }
    EquationClipboard.write(try PDFWriter.make(Equation(root: Slot(text: "y+1"))), to: pb)
    #expect(PagesSelection.equationPDF(on: pb) == nil)
}

/// What Pages writes for Cmd+C on a selected picture: a new PDF without our metadata as
/// com.adobe.pdf, and the original bytes in a resource type.
@MainActor
@Test func findsOurPDFInPagesResourceType() throws {
    let eq = Equation(root: Slot(text: "a+b"))
    let ours = try PDFWriter.make(eq)
    let stripped = try #require(PDFDocumentData.withoutMetadata(ours.data))
    #expect(PDFReader.read(stripped) == nil)

    let pb = uniquePasteboard()
    defer { pb.releaseGlobally() }
    let item = NSPasteboardItem()
    item.setData(stripped, forType: .pdf)
    item.setData(Data("not a pdf".utf8), forType: tspType)
    item.setData(ours.data, forType: resourceType)
    pb.clearContents()
    pb.writeObjects([item])

    let found = try #require(PagesSelection.equationPDF(on: pb))
    #expect(found.contents.equation == eq)
    #expect(found.data == ours.data)
    #expect(found.isObjectSelection)
}

@MainActor
@Test func otherPicturesAreNotOurs() throws {
    let pb = uniquePasteboard()
    defer { pb.releaseGlobally() }
    let plain = try #require(PDFDocumentData.withoutMetadata(try PDFWriter.make(Equation(root: Slot(text: "z"))).data))
    pb.clearContents()
    pb.setData(plain, forType: resourceType)
    pb.setData(plain, forType: .pdf)
    #expect(PagesSelection.equationPDF(on: pb) == nil)
    pb.clearContents()
    pb.setString("x", forType: .string)
    #expect(PagesSelection.equationPDF(on: pb) == nil)
}

@MainActor
@Test func snapshotRestoresEveryItemAndType() throws {
    let pb = uniquePasteboard()
    defer { pb.releaseGlobally() }
    let a = NSPasteboardItem(), b = NSPasteboardItem()
    a.setString("hello", forType: .string)
    a.setData(Data([1, 2, 3]), forType: .init("com.example.custom"))
    b.setString("second", forType: .string)
    pb.clearContents()
    pb.writeObjects([a, b])

    let snap = PasteboardSnapshot(pb)
    EquationClipboard.write(try PDFWriter.make(Equation(root: Slot(text: "q"))), to: pb)
    #expect(pb.string(forType: .string) == nil)
    snap.restore(to: pb)

    let items = try #require(pb.pasteboardItems)
    #expect(items.count == 2)
    #expect(items[0].string(forType: .string) == "hello")
    #expect(items[0].data(forType: .init("com.example.custom")) == Data([1, 2, 3]))
    #expect(items[1].string(forType: .string) == "second")
}

@MainActor
@Test func pagesHostTargetsAndTitle() {
    let me = NSRunningApplication.current
    let new = PagesHost(app: me)
    #expect(new.target == .caret)
    #expect(new.load() == nil)
    #expect(new.returnTitle == "Close and Return to Pages")
    let eq = Equation(root: Slot(text: "x"))
    let edit = PagesHost(app: me, editing: eq)
    #expect(edit.target == .selection)
    #expect(edit.load() == eq)
}

/// Re-saves a PDF through PDFKit-free CoreGraphics drawing: same page, no Info or XMP.
enum PDFDocumentData {
    static func withoutMetadata(_ data: Data) -> Data? {
        guard let doc = CGPDFDocument(CGDataProvider(data: data as CFData)!), let page = doc.page(at: 1) else { return nil }
        var box = page.getBoxRect(.mediaBox)
        let out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        ctx.beginPDFPage(nil)
        ctx.drawPDFPage(page)
        ctx.endPDFPage()
        ctx.closePDF()
        return out as Data
    }
}
