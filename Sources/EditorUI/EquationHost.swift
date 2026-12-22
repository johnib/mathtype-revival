// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathExport

/// Where an equation comes from and goes to (docs/archive/phase2-plan.md, section 1).
/// `StandaloneHost` has no document; `PagesHost` (PagesBridge) inserts into Pages.
@MainActor
public protocol EquationHost: AnyObject {
    /// Title of File > Close and Return.
    var returnTitle: String { get }
    /// Edit > Copy writes here (the user's clipboard unless a host says otherwise).
    var copyPasteboard: NSPasteboard { get }
    /// The equation to edit, or nil for a new one.
    func load() -> Equation?
    /// Hands the finished picture to the host: File > Update and Close and Return.
    /// The editor never calls it with an empty equation.
    func commit(_ pdf: EquationPDF) async throws
    /// The window closed with an empty equation: take out the picture this host put in (File >
    /// Update) or opened for editing, so the document holds what the window held (#85).
    /// Nothing to do if there is none.
    func removeEquation() async throws
    /// A commit or removal is about to start (Close and Return, File > Update), before the
    /// close gives the other app the front. A host that types into that app holds the user's
    /// keys from here (#181).
    /// `closing`: the editor is closing (Close and Return); every key the app gets until the
    /// commit is done belongs to the other app.
    func willCommit(closing: Bool)
    /// The editor window gets the keyboard, or lost it. While it has it, a host that holds the
    /// user's keys does so from the Cmd+S or Cmd+W press on: keys typed right after it are under
    /// way before the editor handles that press.
    func editorHasKeyboard(_ has: Bool)
    /// The editor window is about to be shown and asks for the keyboard. It may not get it: another app
    /// can keep it. `editorHasKeyboard` follows when it does.
    func editorAsksForKeyboard()
    /// File > Update: the host's app has the keyboard for the commit. The host calls this after
    /// the commit, before it types the keys it held. The editor asks `hostHasFront` and takes the
    /// keyboard back directly after a yes; with another app in front it leaves it there. It
    /// answers true in both cases: the held keys are for the editor and for no other app. False:
    /// no Update, or the editor is closed.
    var editorTakesKeyboardBack: (@MainActor (_ hostHasFront: @MainActor () -> Bool) -> Bool)? { get set }
    /// Name of the document the equation goes to, for the window title (nil: none).
    var documentName: String? { get }
}

public extension EquationHost {
    var copyPasteboard: NSPasteboard { UserClipboard.pasteboard }
    var documentName: String? { nil }
    func removeEquation() async throws {}
    func willCommit(closing: Bool) {}
    func editorHasKeyboard(_ has: Bool) {}
    func editorAsksForKeyboard() {}
    var editorTakesKeyboardBack: (@MainActor (_ hostHasFront: @MainActor () -> Bool) -> Bool)? { get { nil } set {} }
}

/// No document: commit puts the picture on the pasteboard, like Edit > Copy.
@MainActor
public final class StandaloneHost: EquationHost {
    public let pasteboard: NSPasteboard
    public var returnTitle: String { MainMenu.closeAndReturnTitle }
    public var copyPasteboard: NSPasteboard { pasteboard }

    public init(pasteboard: NSPasteboard = UserClipboard.pasteboard) { self.pasteboard = pasteboard }

    public func load() -> Equation? { nil }

    public func commit(_ pdf: EquationPDF) {
        EquationClipboard.write(pdf, to: pasteboard)
    }
}

/// Pasteboard form of an equation: RTFD with the PDF as an inline text attachment
/// plus a trailing U+200B (so Pages leaves a text caret after the paste, see
/// docs/archive/spikes/phase2-ax/rtfd-zw.swift), and the plain PDF.
public enum EquationClipboard {
    public static let filename = "equation.pdf"
    public static let zeroWidthSpace = "\u{200B}"
    /// Hair space. Between a Hebrew word and the equation in a left-to-right line: with no space there, Pages draws the
    /// two on top of each other, also with a U+200B (#630, measured). It is about 0.2 pt wide in the font of Pages.
    public static let thinSpace = "\u{200A}"

    public static func attributedString(for pdf: EquationPDF, afterThinSpace: Bool = false) -> NSAttributedString {
        let wrapper = FileWrapper(regularFileWithContents: pdf.data)
        wrapper.preferredFilename = filename
        let attachment = NSTextAttachment(fileWrapper: wrapper)
        // Apps that honor the bounds put the baseline right; Pages ignores them (#1).
        attachment.bounds = CGRect(x: 0, y: -pdf.descent, width: pdf.size.width, height: pdf.size.height)
        let s = NSMutableAttributedString(attributedString: NSAttributedString(attachment: attachment))
        s.append(NSAttributedString(string: zeroWidthSpace))
        if afterThinSpace { s.insert(NSAttributedString(string: thinSpace), at: 0) }
        return s
    }

    public static func rtfd(for pdf: EquationPDF, afterThinSpace: Bool = false) -> Data? {
        let s = attributedString(for: pdf, afterThinSpace: afterThinSpace)
        return s.rtfd(from: NSRange(location: 0, length: s.length), documentAttributes: [:])
    }

    /// `temporary`: for a paste by the app, not a copy by the user (`ClipboardMarks`).
    public static func write(_ pdf: EquationPDF, to pasteboard: NSPasteboard, temporary: Bool = false, afterThinSpace: Bool = false) {
        let rich = rtfd(for: pdf, afterThinSpace: afterThinSpace).map { [(type: NSPasteboard.PasteboardType.rtfd, data: $0)] } ?? []
        ClipboardMarks.write(rich + [(.pdf, pdf.data)], to: pasteboard, temporary: temporary)
    }
}
