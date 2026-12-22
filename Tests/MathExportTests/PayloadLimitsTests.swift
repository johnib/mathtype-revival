// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
import MathCore
@testable import MathExport

/// Oversize PDFs and payload strings are turned away before parsing (#73).

/// `pdf` grown to `bytes` with a comment after its end, then its trailer again, so it still opens.
func paddedPDF(_ pdf: Data, to bytes: Int) throws -> Data {
    let tail = try #require(pdf.range(of: Data("startxref".utf8), options: .backwards))
    let trailer = pdf[tail.lowerBound...]
    var out = pdf
    out.append(Data("\n%".utf8))
    out.append(Data(repeating: UInt8(ascii: " "), count: bytes - pdf.count - 3 - trailer.count))
    out.append(Data("\n".utf8))
    out.append(trailer)
    return out
}

private let eq = Equation(root: Slot(text: "x+1"))

@Test func pdfAtTheByteLimitIsRead() throws {
    let pdf = try paddedPDF(PDFWriter.make(eq).data, to: PDFReader.maxBytes)
    #expect(pdf.count == PDFReader.maxBytes)
    #expect(PDFReader.read(pdf)?.equation == eq)
}

@Test func pdfOverTheByteLimitIsNotRead() throws {
    let pdf = try paddedPDF(PDFWriter.make(eq).data, to: PDFReader.maxBytes + 1)
    #expect(PDFReader.read(pdf) == nil)
}

@Test func payloadStringOverTheByteLimitIsRejected() throws {
    let s = try Payload.encode(eq)
    let limit = Payload.prefix.utf8.count + EquationCodec.Limits.maxPayloadBytes
    let atLimit = s + String(repeating: " ", count: limit - s.utf8.count)
    #expect(Payload.decode(atLimit) == eq)
    #expect(Payload.decode(atLimit + " ") == nil)
}
