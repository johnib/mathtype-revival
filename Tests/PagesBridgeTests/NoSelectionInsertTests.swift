// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import Diagnostics
import MathCore
import MathExport
import Testing
@testable import EditorUI
@testable import PagesBridge

// #673: a new equation goes in with no selection that the user can see. Pages shows only in Edit > Undo what it
// has handled.

/// A paragraph in Pages with the Baseline Shift of each character, as measured: a paste takes the shift of the
/// character before the caret, typed text that of the caret, and a move sets the caret's to that of the text.
@MainActor
private final class Doc: TextSending, SelectionReading, LastActionReading, BaselineShifting {
    struct Char: Equatable { var c: Character; var shift = 0.0 }
    var chars: [Char]
    var caret: Int
    var caretShift = 0.0
    var hasShownASelection = false
    /// What Pages did last, and what its menu shows: only `forTheMenus` brings that up to date.
    var last = "Undo Typing"
    var shown: String? = "Undo Typing"
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    /// The number of the key that Pages throws away.
    var dropped: Int?
    var count = 0

    init(_ text: String, caret: Int) {
        chars = text.map { Char(c: $0) }
        self.caret = caret
    }

    var text: String { String(chars.map(\.c)) }
    /// The text with no characters of the app.
    var ofTheUser: String { String(chars.map(\.c).filter { !"\u{200B}\u{200A}\u{FFFC}".contains($0) }) }

    private func isDropped() -> Bool {
        defer { count += 1 }
        return count == dropped
    }

    func send(_ posted: KeySender.Key) throws {
        if posted == .forTheMenus { return shown = last }
        guard let key = try PagesKeys.read(posted)?.asArrow, !isDropped() else { return }
        switch key {
        case .left: move(-1)
        case .right: move(1)
        case .shiftLeft, .shiftRight: hasShownASelection = true
        case .backspace:
            guard caret > 0 else { return }
            caret -= 1
            chars.remove(at: caret)
            caretShift = before
            last = "Undo Typing"
        case .paste:
            let isPicture = pasteboard.data(forType: .pdf) != nil
            put(isPicture ? "\u{FFFC}\u{200B}" : pasteboard.string(forType: .string) ?? "", shift: before)
            last = "Undo Paste"
        default: break
        }
    }

    func type(_ text: String) throws {
        guard !isDropped() else { return }
        put(text, shift: caretShift)
        last = "Undo Typing"
    }

    private var before: Double { caret > 0 ? chars[caret - 1].shift : 0 }
    private func put(_ text: String, shift: Double) {
        chars.insert(contentsOf: text.map { Char(c: $0, shift: shift) }, at: caret)
        caret += text.count
        caretShift = shift
    }
    private func move(_ step: Int) {
        caret = min(max(caret + step, 0), chars.count)
        caretShift = before
    }

    func hasSelection(pid: pid_t) -> Bool? { false }
    func lastAction(pid: pid_t) -> String? { shown }
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        caretShift = points
        return ("?", "\(points) pt (menu)")
    }

    func commit() async throws {
        let host = PagesHost(app: .current, editing: nil, target: nil)
        host.keys = self
        host.selection = self
        host.shifter = self
        host.keyboardHold = FakeHold()
        host.dialogs = FakeDialogs()
        host.textCaret = FakeCaret()
        host.pasteboard = pasteboard
        defer { pasteboard.releaseGlobally() }
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.pagesAnswers = { _ in true }
        host.pagesIsFront = { true }
        host.activator = {}
        host.keysTimeout = 0.1
        host.copyTimeout = 0.1
        ClipboardLoan.on(pasteboard).quiet = .zero
        try await host.commit(Self.pdf)
    }

    static let pdf: EquationPDF = {
        var e = Equation()
        e.root.items = TeXReader.items("\\frac{a}{b}") ?? []
        return try! PDFWriter.make(e) // swiftlint:disable:this force_try
    }()
}

@MainActor
@Suite struct NoSelectionInsertTests {
    /// The space for a Hebrew word (#630) comes only with a Hebrew or Arabic keyboard on this Mac.
    private var space: String { KeyLayout.hasRightToLeftKeyboard ? "\u{200A}" : "" }

    @Test(arguments: [("", 0), ("teh", 3), ("one two", 4), ("one", 0)])
    func theUserSeesNoSelectionAndNoJump(text: String, caret: Int) async throws {
        let doc = Doc(text, caret: caret)
        try await doc.commit()
        #expect(!doc.hasShownASelection)
        let i = text.index(text.startIndex, offsetBy: caret)
        #expect(doc.text == text[..<i] + space + "\u{FFFC}\u{200B}" + text[i...])
        // The picture alone has the shift, and the text that comes next has none.
        #expect(Doc.pdf.descent > 0)
        #expect(doc.chars.filter { $0.shift != 0 } == [.init(c: "\u{FFFC}", shift: -Doc.pdf.descent)])
        #expect(doc.caret == caret + space.count + 2)
        #expect(doc.caretShift == 0)
    }

    /// The user pasted something just before: Edit > Undo has the name of a paste from the start.
    @Test func afterAPasteOfTheUser() async throws {
        let doc = Doc("one", caret: 3)
        (doc.last, doc.shown) = ("Undo Paste", "Undo Paste")
        try await doc.commit()
        #expect(doc.text == "one" + space + "\u{FFFC}\u{200B}")
        #expect(!doc.hasShownASelection)
    }

    /// Pages can throw a key away, for example the one that closes a spelling suggestion. The text of the user stays.
    @Test(arguments: 0..<9, ["Undo Typing", "Undo Paste"])
    func aLostKeyDeletesNoTextOfTheUser(key: Int, before: String) async throws {
        let doc = Doc("one two", caret: 4)
        (doc.last, doc.shown) = (before, before)
        doc.dropped = key
        try? await doc.commit()
        #expect(doc.ofTheUser == "one two", "key \(key)")
    }

    /// The paste of the equation is lost: the close says so, and no Backspace goes out.
    @Test func aLostPasteIsAnError() async throws {
        let doc = Doc("one two", caret: 4)
        doc.dropped = 3 // the mark, Left, the typed U+200B, the paste
        await #expect(throws: PagesBridgeError.insertNotConfirmed) { try await doc.commit() }
        #expect(doc.count == 4)
        #expect(doc.ofTheUser == "one two")
    }

    /// Edit > Undo cannot be read (Pages in another language): the way with a selection.
    @Test func withNoNameInTheMenuTheOtherWayIsUsed() async throws {
        let doc = Doc("one", caret: 3)
        doc.shown = nil
        try? await doc.commit()
        #expect(doc.hasShownASelection)
    }
}
