// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Foundation
import ImageIO
import Testing
import MathCore
import MathLayout
@testable import MathExport

@Test func payloadRoundTrip() throws {
    let eq = Equation(root: Slot(text: "x+1"))
    let s = try Payload.encode(eq)
    #expect(s.hasPrefix("MTRV1:"))
    #expect(Payload.decode(s) == eq)
}

@Test func payloadRejectsForeignStrings() {
    #expect(Payload.decode("{\"formatVersion\":1}") == nil)
    #expect(Payload.decode("MTRV1:not json") == nil)
}

private let sample = Equation(root: Slot(text: "sinx+2y=3<\u{3B1}&"))

@Test func pdfRoundTripKeepsEquationAndDescent() throws {
    let pdf = try PDFWriter.make(sample)
    let back = try #require(PDFReader.read(pdf.data))
    #expect(back.equation == sample)
    #expect(back.descent == pdf.descent)
    #expect(back.size == pdf.size)
    #expect(back.source == .info)
}

@Test func pdfBoxIsCeiledLayoutAndBaselineAtDescent() throws {
    let eq = Equation(root: Slot(text: "sin2+3=5")) // upright glyphs: ink inside the advance box
    let row = LinearLayout().layout(eq.root)
    #expect(row.inkBounds.minX >= 0 && Double(row.inkBounds.maxX) <= row.width)
    let pdf = try PDFWriter.make(eq)
    #expect(pdf.descent == ceil(row.descent))
    let w: Double = ceil(row.width), h: Double = ceil(row.ascent) + ceil(row.descent)
    #expect(Double(pdf.size.width) == w)
    #expect(Double(pdf.size.height) == h)
}

@Test func descentIsWholePoints() throws {
    // Pages' Baseline Shift takes whole points (#34); "y+1" has a fractional font descent.
    for text in ["y+1", "x", "gjpq", "sin2+3=5"] {
        let eq = Equation(root: Slot(text: text))
        let row = LinearLayout().layout(eq.root)
        let pdf = try PDFWriter.make(eq)
        #expect(pdf.descent == pdf.descent.rounded(), "\(text): \(pdf.descent)")
        #expect(pdf.descent >= row.descent)
    }
}

@Test func italicOverhangGrowsThePage() throws {
    // Times Italic f sticks out right of its advance.
    let eq = Equation(root: Slot(text: "f"))
    let row = LinearLayout().layout(eq.root)
    #expect(Double(row.inkBounds.maxX) > row.width)
    let pdf = try PDFWriter.make(eq)
    #expect(pdf.size.width >= row.inkBounds.maxX)
}

@Test func xmpFallbackWhenInfoIsGone() throws {
    let pdf = try PDFWriter.make(sample)
    // Rewrite the PDF with an empty Info dict but the same XMP stream.
    let xmp = XMP.packet(payload: try Payload.encode(sample), descent: pdf.descent)
    let data = NSMutableData()
    var box = CGRect(origin: .zero, size: pdf.size)
    let ctx = try #require(CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil))
    ctx.addDocumentMetadata(xmp as CFData)
    ctx.beginPDFPage(nil); ctx.endPDFPage(); ctx.closePDF()
    let back = try #require(PDFReader.read(data as Data))
    #expect(back.source == .xmp)
    #expect(back.equation == sample)
    #expect(back.descent == pdf.descent)
}

@Test func pdfInfoAndXMPCarryThePayload() throws {
    let pdf = try PDFWriter.make(sample)
    let doc = try #require(CGPDFDocument(CGDataProvider(data: pdf.data as CFData)!))
    let info = try #require(doc.info)
    for key in ["Keywords", "Subject"] {
        var s: CGPDFStringRef?
        #expect(CGPDFDictionaryGetString(info, key, &s))
        #expect((s.flatMap { CGPDFStringCopyTextString($0) } as String?)?.hasPrefix("MTRV1:") == true)
    }
    // The XMP stream has the payload XML-escaped, and the descent.
    let xml = try #require(PDFReader.xmpString(doc))
    #expect(xml.contains("<mtr:payload>MTRV1:"))
    #expect(xml.contains("&lt;"))
    #expect(xml.contains("<mtr:descent>\(pdf.descent)</mtr:descent>"))
}

@Test func foreignPDFHasNoPayload() throws {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 10, height: 10)
    let ctx = try #require(CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box,
                                     [kCGPDFContextKeywords: "hello"] as CFDictionary))
    ctx.beginPDFPage(nil); ctx.endPDFPage(); ctx.closePDF()
    #expect(PDFReader.read(data as Data) == nil)
    #expect(PDFReader.read(Data("not a pdf".utf8)) == nil)
}

@Test func pngHasInkAtScale() throws {
    let png = try PNGWriter.make(Equation(root: Slot(text: "x")), scale: 4)
    let src = try #require(CGImageSourceCreateWithData(png as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
    let pdf = try PDFWriter.make(Equation(root: Slot(text: "x")))
    #expect(image.width == Int(pdf.size.width * 4))
    #expect(image.height == Int(pdf.size.height * 4))
}
