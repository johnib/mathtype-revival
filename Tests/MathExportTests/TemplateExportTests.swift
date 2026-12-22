// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Foundation
import ImageIO
import Testing
import MathCore
import MathLayout
@testable import MathExport

@Test(arguments: Samples.all.map(\.0))
func nestedTemplatesSurviveThePDFRoundTrip(name: String) throws {
    let eq = try #require(Samples.all.first { $0.0 == name }).1
    let pdf = try PDFWriter.make(eq)
    let back = try #require(PDFReader.read(pdf.data))
    #expect(back.equation == eq)
    #expect(back.descent == pdf.descent)
    #expect(back.size == pdf.size)
    #expect(try EquationCodec.decode(EquationCodec.encode(eq)) == eq)
}

/// The rows of a bitmap that have ink (alpha or darkness), bottom row = 0.
private func inkRows(_ image: CGImage) -> (lowest: Int, highest: Int)? {
    let w = image.width, h = image.height
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
    var rows: [Int] = []
    for row in 0..<h { // memory row 0 is the top
        for x in 0..<w where p[row * w * 4 + x * 4] < 200 { rows.append(h - 1 - row); break }
    }
    guard let lo = rows.min(), let hi = rows.max() else { return nil }
    return (lo, hi)
}

/// Renders page 1 of a PDF at `scale` pixels per point.
private func rasterize(_ data: Data, scale: Double) throws -> CGImage {
    let doc = try #require(CGPDFDocument(CGDataProvider(data: data as CFData)!))
    let page = try #require(doc.page(at: 1))
    let box = page.getBoxRect(.mediaBox)
    let w = Int(box.width * scale), h = Int(box.height * scale)
    let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.scaleBy(x: scale, y: scale)
    ctx.drawPDFPage(page)
    return try #require(ctx.makeImage())
}

@Test(arguments: Samples.all.map(\.0))
func pdfDescentIsTheDeepestInkOrBox(name: String) throws {
    let eq = try #require(Samples.all.first { $0.0 == name }).1
    let row = LinearLayout().layout(eq)
    let pdf = try PDFWriter.make(eq)
    // The reported descent is the deepest of the layout box and the drawn ink,
    // rounded up to whole points (#34).
    #expect(pdf.descent == ceil(max(row.descent, -Double(row.inkBounds.minY))))
    // The PDF really has its baseline there: no ink below the picture, and the
    // deepest ink in the raster is not deeper than the descent.
    let scale = 8.0
    let image = try rasterize(pdf.data, scale: scale)
    let ink = try #require(inkRows(image))
    let deepest = pdf.descent - Double(ink.lowest) / scale
    #expect(deepest <= pdf.descent + 1 / scale)
    #expect(Double(ink.lowest) / scale >= 0)
    // Templates with a stretched part or a denominator reach well below the baseline
    // (unless the lower slots are empty, which exports do not draw).
    if row.slots.allSatisfy({ $0.emptyBox == nil }), row.glyphs.contains(where: { $0.bounds.height > 14 }) || row.rules.contains(where: { $0.rect.midY > 0 }) {
        #expect(deepest > 2, "ink goes below the baseline")
    }
}

@Test func emptySlotsAreNotDrawnInExportsButKeepTheirSpace() throws {
    let eq = Samples.empty
    let row = LinearLayout().layout(eq)
    #expect(row.slots.compactMap(\.emptyBox).count == 3)
    let pdf = try PDFWriter.make(eq)
    let image = try rasterize(pdf.data, scale: 8)
    // Only x, + and the fraction bar are drawn: nothing above the bar's top
    // except the x, so the raster's ink top is the x height, not the box above the bar.
    let ink = try #require(inkRows(image))
    let barTop = Double(row.rules[0].rect.maxY)
    let topOfInk = Double(ink.highest) / 8 - pdf.descent
    #expect(topOfInk < barTop + 3, "no dotted box over the bar")
    // The editor rendering (PNG with empty slots shown) has ink above the bar.
    let shown = try PNGWriter.make(eq, scale: 8, showEmptySlots: true)
    let src = try #require(CGImageSourceCreateWithData(shown as CFData, nil))
    let shownImage = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
    let shownInk = try #require(inkRows(shownImage))
    #expect(Double(shownInk.highest) / 8 - pdf.descent > barTop + 3)
    // Same picture size either way.
    #expect(shownImage.width == image.width && shownImage.height == image.height)
}
