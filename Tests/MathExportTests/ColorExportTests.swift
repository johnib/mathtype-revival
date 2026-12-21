import CoreGraphics
import Foundation
import Testing
import MathCore
@testable import MathExport

// #164: Format > Color in LaTeX (xcolor) and MathML (mathcolor). Pages LaTeX has none.

private let red = EquationColor(red: 255, green: 0, blue: 0)
private func eq(_ items: [Item]) -> Equation { Equation(root: Slot(items: items)) }

@Test func latexColorsCharactersOperatorsFunctionsAndTemplates() {
    let items: [Item] = [.char(Char("x", color: red)), .char(Char("+", color: red)), .char(Char("y"))]
    #expect(LaTeXWriter.latex(eq(items)) == "{\\color[RGB]{255,0,0}x}\\mathbin{{\\color[RGB]{255,0,0}+}}y")
    let rel: [Item] = [.char(Char("a")), .char(Char("=", color: red)), .char(Char("b"))]
    #expect(LaTeXWriter.latex(eq(rel)) == "a\\mathrel{{\\color[RGB]{255,0,0}=}}b")
    let sin = Slot(text: "sinx").colored(red).items
    #expect(LaTeXWriter.latex(eq(sin)) == "\\mathop{{\\color[RGB]{255,0,0}\\sin}}{\\color[RGB]{255,0,0}x}")
    var f = Template(.fraction, [Slot(text: "a"), Slot(text: "b")])
    f.color = red
    #expect(LaTeXWriter.latex(eq([.template(f)])) == "{\\color[RGB]{255,0,0}\\frac{a}{b}}")
    // A script is not grouped: it stays attached to its base.
    var sup = Template(.superscript, [Slot(text: "2")])
    sup.color = red
    #expect(LaTeXWriter.latex(eq([.char(Char("x")), .template(sup)])) == "x^{2}")
    #expect(PagesLaTeX.make(eq(items)).latex == "x+y", "Pages gets no color")
}

@Test func mathMLColorsTokensAndTemplates() {
    let items: [Item] = [.char(Char("x", color: red)), .char(Char("2", color: red)), .char(Char("y"))]
    let out = MathMLWriter.mathML(eq(items))
    #expect(out.contains("<mi mathcolor=\"#FF0000\">x</mi><mn mathcolor=\"#FF0000\">2</mn><mi>y</mi>"), "\(out)")
    var f = Template(.fraction, [Slot(text: "a"), Slot(text: "b")])
    f.color = red
    #expect(MathMLWriter.mathML(eq([.template(f)])).contains("<mfrac mathcolor=\"#FF0000\">"))
}

/// The pasted PDF picture keeps the color: drawn back, a red x has red pixels.
@Test func pdfKeepsTheColor() throws {
    func redPixels(_ c: EquationColor?) throws -> Int {
        let pdf = try PDFWriter.make(eq([.char(Char("x", size: .symbol, color: c))]))
        let doc = try #require(CGPDFDocument(CGDataProvider(data: pdf.data as CFData)!))
        let page = try #require(doc.page(at: 1))
        let box = page.getBoxRect(.mediaBox)
        let w = Int(box.width * 4), h = Int(box.height * 4)
        let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: 4, y: 4)
        ctx.drawPDFPage(page)
        let data = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
        var n = 0
        for i in 0..<(w * h) where data[i * 4] > 200 && data[i * 4 + 1] < 80 && data[i * 4 + 2] < 80 { n += 1 }
        return n
    }
    #expect(try redPixels(red) > 10)
    #expect(try redPixels(nil) == 0)
}
