// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Foundation
import MathCore
import MathLayout

/// An exported equation picture.
public struct EquationPDF: Equatable, Sendable {
    public var data: Data
    /// Page size in points (the mediaBox).
    public var size: CGSize
    /// Distance from the bottom of the picture to the baseline, in points.
    public var descent: Double
}

/// Writes an equation as a one-page PDF. The baseline is at y = descent; the
/// mediaBox is the ceiling of the width and of ascent + descent. The payload
/// goes into the Info dict (Keywords, Subject) and into XMP with the descent.
public enum PDFWriter {
    public static let creator = "MathType Revival"

    public static func make(_ equation: Equation, layout engine: LinearLayout = LinearLayout()) throws -> EquationPDF {
        let row = engine.layout(equation.root)
        let page = PageGeometry(row, wholeDescent: true)
        let size = page.size, descent = page.descent

        let payload = try Payload.encode(equation)
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        let info: [CFString: Any] = [
            kCGPDFContextKeywords: payload,
            kCGPDFContextSubject: payload,
            kCGPDFContextCreator: creator,
        ]
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary) else {
            throw CocoaError(.fileWriteUnknown)
        }
        ctx.addDocumentMetadata(XMP.packet(payload: payload, descent: descent) as CFData)
        ctx.beginPDFPage(nil)
        Renderer.draw(row, in: ctx, at: page.origin)
        ctx.endPDFPage()
        ctx.closePDF()
        return EquationPDF(data: data as Data, size: size, descent: descent)
    }
}

/// Picture box for a row: the advance box grown to hold glyph outlines that
/// stick out of it (e.g. italic f). Baseline origin at (left, descent).
/// For the PDF the descent is rounded up to whole points: Pages' Baseline Shift
/// takes whole points only, so a whole descent puts the picture exactly on the
/// baseline (#34).
struct PageGeometry {
    let left: Double
    let descent: Double
    let size: CGSize

    init(_ row: RowLayout, wholeDescent: Bool = false) {
        let ink = row.inkBounds
        left = max(0, -Double(ink.minX))
        let deepest = max(row.descent, -Double(ink.minY))
        descent = wholeDescent ? ceil(deepest) : deepest
        let right = max(row.width, Double(ink.maxX))
        let ascent = max(row.ascent, Double(ink.maxY))
        size = CGSize(width: ceil(left + right), height: ceil(ascent + descent))
    }

    var origin: CGPoint { CGPoint(x: left, y: descent) }
}

enum XMP {
    static let namespace = "urn:mathtype-revival:1"

    static func packet(payload: String, descent: Double) -> Data {
        let xml = """
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>\
        <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">\
        <rdf:Description rdf:about="" xmlns:mtr="\(namespace)">\
        <mtr:payload>\(escape(payload))</mtr:payload><mtr:descent>\(descent)</mtr:descent>\
        </rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end="w"?>
        """
        return Data(xml.utf8)
    }

    /// The text of the first `<mtr:name>` element, unescaped.
    static func value(_ name: String, in xml: String) -> String? {
        guard let open = xml.range(of: "<mtr:\(name)>"),
              let close = xml.range(of: "</mtr:\(name)>", range: open.upperBound..<xml.endIndex) else { return nil }
        return unescape(String(xml[open.upperBound..<close.lowerBound]))
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}

/// What `PDFReader` finds in a PDF.
public struct EquationPDFContents: Equatable, Sendable {
    public enum Source: String, Sendable { case info, xmp }
    public var equation: Equation
    /// From XMP; nil if the PDF has no XMP descent.
    public var descent: Double?
    public var size: CGSize
    /// Where the payload was found.
    public var source: Source
}

/// Reads our payload back: Info dict first (Keywords, then Subject), then XMP.
public enum PDFReader {
    /// Larger PDFs are not read: ours stay under 1 MB even for a 64 x 64 matrix (#73).
    public static let maxBytes = 8 << 20

    public static func read(_ data: Data) -> EquationPDFContents? {
        guard data.count <= maxBytes, let provider = CGDataProvider(data: data as CFData),
              let doc = CGPDFDocument(provider), let page = doc.page(at: 1) else { return nil }
        let size = page.getBoxRect(.mediaBox).size
        let xml = xmpString(doc)
        let descent = xml.flatMap { XMP.value("descent", in: $0) }.flatMap(Double.init)

        for (s, source) in payloads(doc, xml: xml) {
            if let eq = Payload.decode(s) { return EquationPDFContents(equation: eq, descent: descent, size: size, source: source) }
        }
        return nil
    }

    /// One of our PDFs, but `read` gives nil: its data is from a newer version of the app, or damaged (#515).
    public static func hasUnreadablePayload(_ data: Data) -> Bool {
        guard data.count <= maxBytes, let provider = CGDataProvider(data: data as CFData),
              let doc = CGPDFDocument(provider) else { return false }
        let all = payloads(doc, xml: xmpString(doc)).map(\.0)
        return all.contains(where: Payload.isPayload) && !all.contains { Payload.decode($0) != nil }
    }

    /// The strings at the places of a payload, in the order of the read.
    private static func payloads(_ doc: CGPDFDocument, xml: String?) -> [(String, EquationPDFContents.Source)] {
        var out: [(String, EquationPDFContents.Source)] = []
        if let info = doc.info {
            for key in ["Keywords", "Subject"] { if let s = string(info, key) { out.append((s, .info)) } }
        }
        if let xml, let s = XMP.value("payload", in: xml) { out.append((s, .xmp)) }
        return out
    }

    private static func string(_ dict: CGPDFDictionaryRef, _ key: String) -> String? {
        var s: CGPDFStringRef?
        guard CGPDFDictionaryGetString(dict, key, &s), let s,
              let text = CGPDFStringCopyTextString(s) else { return nil }
        return text as String
    }

    static func xmpString(_ doc: CGPDFDocument) -> String? {
        guard let catalog = doc.catalog else { return nil }
        var stream: CGPDFStreamRef?
        guard CGPDFDictionaryGetStream(catalog, "Metadata", &stream), let stream else { return nil }
        var format = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(stream, &format) else { return nil }
        return String(decoding: data as Data, as: UTF8.self)
    }
}
