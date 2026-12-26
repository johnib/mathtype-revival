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
    /// What Pages did last, and what its menu shows: only a key with Control brings that up to date.
    var last = "Undo Typing"
    var shown: String? = "Undo Typing"
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    /// The number of the key that Pages throws away.
    var dropped: Int?
    /// Keys that no command in Pages takes: the alert sound.
    var sounds = 0
    /// Another program writes to the clipboard directly before this key.
    var otherProgramBefore: Int?
    /// The name of the first paste never comes (a slow Pages).
    var firstNameIsLate = false
    let pasteName = PagesHost.PasteName()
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
        if posted == .forTheMenus { sounds += 1; return shown = last }
        if count == otherProgramBefore {
            pasteboard.clearContents()
            pasteboard.setString("other", forType: .string)
        }
        defer { if posted.flags.contains(.maskControl), !(firstNameIsLate && count < 5) { shown = last } }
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
    func lastAction(pid: pid_t) -> String? { shown == "" ? nil : shown }
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        caretShift = points
        return ("?", "\(points) pt (menu)")
    }

    func commit(_ pdf: EquationPDF = Doc.pdf) async throws {
        let host = PagesHost(app: .current, editing: nil, target: nil)
        host.keys = self
        host.pasteName = pasteName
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
        try await host.commit(pdf)
    }

    static let pdf: EquationPDF = {
        var e = Equation()
        e.root.items = TeXReader.items("\\frac{a}{b}") ?? []
        return try! PDFWriter.make(e) // swiftlint:disable:this force_try
    }()
}

@MainActor
@Suite struct NoSelectionInsertTests {
    /// The character that brings the shift: a thin space, for a Hebrew word (#630), only with a Hebrew or Arabic
    /// keyboard on this Mac.
    private var bringer: String { KeyLayout.hasRightToLeftKeyboard ? "\u{200A}" : "\u{200B}" }

    @Test(arguments: [("", 0), ("teh", 3), ("one two", 4), ("one", 0)])
    func theUserSeesNoSelectionAndNoJump(text: String, caret: Int) async throws {
        let doc = Doc(text, caret: caret)
        try await doc.commit()
        #expect(!doc.hasShownASelection)
        let i = text.index(text.startIndex, offsetBy: caret)
        #expect(doc.text == text[..<i] + bringer + "\u{FFFC}\u{200B}\u{200B}" + text[i...])
        #expect(doc.chars.first { $0.c == "\u{FFFC}" }?.shift == -Doc.pdf.descent)
        // The text that comes next has no shift.
        #expect(doc.caret == caret + 4)
        #expect(doc.caretShift == 0)
    }

    /// Else the next commit waits 0.6 s for the keys of this one.
    @Test func noKeyWaitsAfterACommit() async throws {
        let doc = Doc("one", caret: 3)
        try await doc.commit()
        #expect(ClipboardLoan.on(doc.pasteboard).keysMayWait == false)
    }

    @Test func pagesPlaysNoSound() async throws {
        let doc = Doc("one", caret: 3)
        try await doc.commit()
        #expect(doc.sounds == 0)
    }

    /// The text before is lower, and the equation has nothing under the baseline: it does not get that shift.
    @Test func loweredTextBeforeDoesNotCount() async throws {
        for pdf in [Doc.pdf, try PDFWriter.make(Equation(root: Slot(text: "x")))] {
            let doc = Doc("one", caret: 3)
            doc.chars = doc.chars.map { .init(c: $0.c, shift: -4) }
            try await doc.commit(pdf)
            #expect(doc.chars.first { $0.c == "\u{FFFC}" }?.shift == -pdf.descent)
        }
    }

    /// The user pasted something just before: Edit > Undo has the name of a paste from the start, which proves nothing.
    @Test(arguments: [true, false]) func afterAPasteOfTheUser(isKnown: Bool) async throws {
        let doc = Doc("one", caret: 3)
        (doc.last, doc.shown) = ("Undo Paste", "Undo Paste")
        if isKnown { doc.pasteName.name = "Undo Paste" }
        try? await doc.commit()
        #expect(doc.hasShownASelection)
        #expect(doc.ofTheUser == "one")
    }

    /// The name of the first paste comes too late: the name of the typed character is no proof of the picture.
    @Test func aLateNameIsNoProof() async throws {
        let doc = Doc("one", caret: 3)
        doc.firstNameIsLate = true
        try? await doc.commit()
        #expect(doc.hasShownASelection)
        #expect(doc.ofTheUser == "one")
    }

    /// Pages can throw a key away. The text of the user stays, and a commit with no error has put in one equation.
    @Test(arguments: 0..<13, ["Undo Typing", "Undo Paste"])
    func aLostKeyDeletesNoTextOfTheUser(key: Int, before: String) async throws {
        let doc = Doc("one two", caret: 4)
        (doc.last, doc.shown) = (before, before)
        doc.dropped = key
        var stopped = false
        do { try await doc.commit() } catch { stopped = true }
        #expect(doc.ofTheUser == "one two", "key \(key)")
        if !stopped, !doc.hasShownASelection {
            #expect(doc.text.filter { $0 == "\u{FFFC}" }.count == 1, "key \(key): \(doc.text.debugDescription)")
        }
    }

    /// The paste of the equation is lost: the close says so, and no Backspace goes out.
    @Test func aLostPasteIsAnError() async throws {
        let doc = Doc("one two", caret: 4)
        doc.dropped = 6 // the first paste, Left twice, the typed character, Right, Left, the paste
        await #expect(throws: PagesBridgeError.insertNotConfirmed) { try await doc.commit() }
        #expect(!doc.text.contains("\u{FFFC}"))
        #expect(doc.ofTheUser == "one two")
    }

    /// Pages pastes the text of another program and not the equation: an error, and no Backspace over that text.
    @Test func thePasteOfAnotherProgramIsNotTheEquation() async throws {
        let doc = Doc("one two", caret: 4)
        doc.otherProgramBefore = 6
        await #expect(throws: PagesBridgeError.otherTextPasted) { try await doc.commit() }
        #expect(doc.text.contains("other"))
    }

    /// Edit > Undo cannot be read (Pages in another language): the way with a selection.
    @Test func withNoNameInTheMenuTheOtherWayIsUsed() async throws {
        let doc = Doc("one", caret: 3)
        doc.shown = nil
        doc.last = ""
        try? await doc.commit()
        #expect(doc.hasShownASelection)
    }
}
