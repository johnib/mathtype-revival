// SPDX-License-Identifier: LicenseRef-MITNC-1.0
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
    // The slots are black in the picture: explicit black inside the red group (#443).
    #expect(LaTeXWriter.latex(eq([.template(f)])) == "{\\color[RGB]{255,0,0}\\frac{{\\color[RGB]{0,0,0}a}}{{\\color[RGB]{0,0,0}b}}}")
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

// #443: a black slot inside a colored template is drawn black; the exports said the template's
// color (a LaTeX \color group and a MathML mathcolor reach the slots). It gets an explicit black.

private let green = EquationColor(red: 0, green: 255, blue: 0)

@Test func aBlackSlotInsideAColoredTemplateStaysBlackInLaTeX() {
    // As in the issue: Format > Color > Green, Cmd+F, p (green), Tab, q (black).
    var f = Template(.fraction, [Slot(items: [.char(Char("p", color: green))]), Slot(text: "q")])
    f.color = green
    #expect(LaTeXWriter.latex(eq([.template(f)]))
            == "{\\color[RGB]{0,255,0}\\frac{{\\color[RGB]{0,255,0}p}}{{\\color[RGB]{0,0,0}q}}}")
    // A black template inside the colored one: its bar is black too.
    var inner = Template(.fraction, [Slot(text: "a"), Slot(text: "b")])
    inner.color = nil
    var outer = Template(.squareRoot, [Slot(items: [.template(inner)])])
    outer.color = green
    #expect(LaTeXWriter.latex(eq([.template(outer)]))
            == "{\\color[RGB]{0,255,0}\\sqrt{{\\color[RGB]{0,0,0}\\frac{a}{b}}}}")
    // Without colors nothing changes.
    #expect(LaTeXWriter.latex(eq([.template(Template(.fraction, [Slot(text: "a"), Slot(text: "b")]))])) == "\\frac{a}{b}")
}

@Test func aBlackSlotInsideAColoredTemplateStaysBlackInMathML() {
    var f = Template(.fraction, [Slot(items: [.char(Char("p", color: green))]), Slot(text: "q")])
    f.color = green
    let out = MathMLWriter.mathML(eq([.template(f)]))
    #expect(out.contains("<mfrac mathcolor=\"#00FF00\">"), "\(out)")
    #expect(out.contains("<mi mathcolor=\"#00FF00\">p</mi>"), "\(out)")
    #expect(out.contains("<mi mathcolor=\"#000000\">q</mi>"), "\(out)")
    #expect(!MathMLWriter.mathML(eq([.template(Template(.fraction, [Slot(text: "a"), Slot(text: "b")]))])).contains("mathcolor"))
}
