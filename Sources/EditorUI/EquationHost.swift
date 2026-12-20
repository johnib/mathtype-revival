import AppKit
import MathCore
import MathExport

/// Where an equation comes from and goes to (docs/phase2-plan.md, section 1).
/// Phase 2 uses `StandaloneHost`; Phase 3 adds a host for Pages.
@MainActor
public protocol EquationHost: AnyObject {
    /// Title of File > Close and Return.
    var returnTitle: String { get }
    /// The equation to edit, or nil for a new one.
    func load() -> Equation?
    /// Hands the finished picture to the host.
    func commit(_ pdf: EquationPDF)
    /// Name of the document the equation goes to, for the window title (nil: none).
    var documentName: String? { get }
}

public extension EquationHost {
    var documentName: String? { nil }
}

/// No document: commit puts the picture on the pasteboard (Edit > Copy uses it).
@MainActor
public final class StandaloneHost: EquationHost {
    public let pasteboard: NSPasteboard
    public var returnTitle: String { "Close and Return" }

    public init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }

    public func load() -> Equation? { nil }

    public func commit(_ pdf: EquationPDF) {
        EquationClipboard.write(pdf, to: pasteboard)
    }
}

/// Pasteboard form of an equation: RTFD with the PDF as an inline text attachment
/// plus a trailing U+200B (so Pages leaves a text caret after the paste, see
/// spikes/phase2-ax/rtfd-zw.swift), and the plain PDF.
public enum EquationClipboard {
    public static let filename = "equation.pdf"
    public static let zeroWidthSpace = "\u{200B}"

    public static func attributedString(for pdf: EquationPDF) -> NSAttributedString {
        let wrapper = FileWrapper(regularFileWithContents: pdf.data)
        wrapper.preferredFilename = filename
        let attachment = NSTextAttachment(fileWrapper: wrapper)
        // Apps that honor the bounds put the baseline right; Pages ignores them (#1).
        attachment.bounds = CGRect(x: 0, y: -pdf.descent, width: pdf.size.width, height: pdf.size.height)
        let s = NSMutableAttributedString(attributedString: NSAttributedString(attachment: attachment))
        s.append(NSAttributedString(string: zeroWidthSpace))
        return s
    }

    public static func rtfd(for pdf: EquationPDF) -> Data? {
        let s = attributedString(for: pdf)
        return s.rtfd(from: NSRange(location: 0, length: s.length), documentAttributes: [:])
    }

    public static func write(_ pdf: EquationPDF, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        if let rtfd = rtfd(for: pdf) { pasteboard.setData(rtfd, forType: .rtfd) }
        pasteboard.setData(pdf.data, forType: .pdf)
    }
}
