import AppKit
import CoreText

/// A fixed "x² + y" PDF in Times 12 pt for the debug "Insert Test Equation" item, until the
/// M1 renderer is merged. Box bottom = font descent; baseline at y = descent.
/// Same method as spikes/phase1/mkpdf.swift.
public enum TestEquation {
    public static func make() -> InlinePDF {
        let roman = CTFontCreateWithName("Times-Roman" as CFString, 12, nil)
        let italic = CTFontCreateWithName("Times-Italic" as CFString, 12, nil)
        let small = CTFontCreateWithName("Times-Roman" as CFString, 7, nil)
        let s = NSMutableAttributedString()
        s.append(NSAttributedString(string: "x", attributes: [.font: italic]))
        s.append(NSAttributedString(string: "2", attributes: [.font: small, .baselineOffset: 5]))
        s.append(NSAttributedString(string: " + ", attributes: [.font: roman]))
        s.append(NSAttributedString(string: "y", attributes: [.font: italic]))
        let line = CTLineCreateWithAttributedString(s)
        var asc: CGFloat = 0, desc: CGFloat = 0, lead: CGFloat = 0
        let w = CTLineGetTypographicBounds(line, &asc, &desc, &lead)
        let descent = ceil(desc)
        var box = CGRect(x: 0, y: 0, width: ceil(w) + 1, height: ceil(asc + desc))

        let data = NSMutableData()
        let consumer = CGDataConsumer(data: data as CFMutableData)!
        let info: [CFString: Any] = [kCGPDFContextCreator: "MathTypeRevival test equation"]
        let ctx = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary)!
        ctx.beginPDFPage(nil)
        ctx.textPosition = CGPoint(x: 0, y: descent)
        CTLineDraw(line, ctx)
        ctx.endPDFPage()
        ctx.closePDF()
        return InlinePDF(data: data as Data, size: box.size, descent: Double(descent))
    }
}
