import AppKit

/// A finished equation picture for a host: PDF bytes, size in points, and the depth of the
/// baseline above the bottom edge. (M1's `MathExport.EquationPDF` maps onto this.)
public struct InlinePDF: Sendable, Equatable {
    public var data: Data
    public var size: CGSize
    public var descent: Double

    public init(data: Data, size: CGSize, descent: Double) {
        self.data = data
        self.size = size
        self.descent = descent
    }
}

/// Pasteboard content that Pages pastes as an inline picture (docs/phase1-results.md).
public enum InlinePasteboard {
    /// U+200B after the attachment keeps Pages in text mode after Cmd+V (#7).
    public static let zeroWidthSpace = "\u{200B}"

    /// RTFD: the PDF as a text attachment, then U+200B.
    public static func rtfd(for pdf: InlinePDF, filename: String = "equation.pdf") -> Data? {
        let fw = FileWrapper(regularFileWithContents: pdf.data)
        fw.preferredFilename = filename
        let att = NSTextAttachment(fileWrapper: fw)
        att.bounds = CGRect(x: 0, y: -pdf.descent, width: pdf.size.width, height: pdf.size.height)
        let s = NSMutableAttributedString(attributedString: NSAttributedString(attachment: att))
        s.append(NSAttributedString(string: zeroWidthSpace))
        return s.rtfd(from: NSRange(location: 0, length: s.length), documentAttributes: [:])
    }

    /// Clears `pasteboard` and writes RTFD + PDF.
    public static func write(_ pdf: InlinePDF, to pasteboard: NSPasteboard = .general) throws {
        guard let rtfd = rtfd(for: pdf) else { throw PagesBridgeError.pasteboardWrite }
        pasteboard.clearContents()
        guard pasteboard.setData(rtfd, forType: .rtfd), pasteboard.setData(pdf.data, forType: .pdf) else {
            throw PagesBridgeError.pasteboardWrite
        }
    }
}
