// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import CoreText
// Makes eq.pdf: "x² + y" with Times 12pt. Box bottom = font descent; records descent in metadata.
let out = CommandLine.arguments[1]
let payload = "EQTEST1:{\"latex\":\"x^2+y\"}"
let font = CTFontCreateWithName("Times-Roman" as CFString, 12, nil)
let ifont = CTFontCreateWithName("Times-Italic" as CFString, 12, nil)
let sfont = CTFontCreateWithName("Times-Roman" as CFString, 7, nil)
let s = NSMutableAttributedString()
s.append(NSAttributedString(string: "x", attributes: [.font: ifont]))
s.append(NSAttributedString(string: "2", attributes: [.font: sfont, .baselineOffset: 5]))
s.append(NSAttributedString(string: " + ", attributes: [.font: font]))
s.append(NSAttributedString(string: "y", attributes: [.font: ifont]))
let line = CTLineCreateWithAttributedString(s)
var asc: CGFloat = 0, desc: CGFloat = 0, lead: CGFloat = 0
let w = CTLineGetTypographicBounds(line, &asc, &desc, &lead)
var box = CGRect(x: 0, y: 0, width: ceil(w) + 1, height: ceil(asc + desc))
let info: [CFString: Any] = [kCGPDFContextKeywords: payload, kCGPDFContextSubject: payload, kCGPDFContextCreator: "EQTEST"]
let ctx = CGContext(URL(fileURLWithPath: out) as CFURL, mediaBox: &box, info as CFDictionary)!
let xmp = "<?xpacket begin=\"\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?><x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description rdf:about=\"\" xmlns:eq=\"urn:eqtest\"><eq:data>\(payload)</eq:data></rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end=\"w\"?>"
ctx.addDocumentMetadata(xmp.data(using: .utf8)! as CFData)
ctx.beginPDFPage(nil)
ctx.textPosition = CGPoint(x: 0, y: ceil(desc))
CTLineDraw(line, ctx)
ctx.endPDFPage()
ctx.closePDF()
print("w=\(w) asc=\(asc) desc=\(desc) box=\(box)")
