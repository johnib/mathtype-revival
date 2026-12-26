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
    /// The selected characters end at the caret.
    var selected = 0
    /// An equation of the app that is selected as text.
    static let old = try! PDFWriter.make(Equation(root: Slot(text: "x"))) // swiftlint:disable:this force_try
    var hasShownASelection = false
    /// What Pages did last, and what its menu shows: only a key with Command or Control brings that up to date.
    var last = "Undo Typing"
    var shown: String? = "Undo Typing"
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    /// The number of the key that Pages throws away.
    var dropped: Int?
    /// Keys that no command in Pages takes: the alert sound.
    var sounds = 0
    var moves = 0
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
        if posted == .forTheMenus {
            if !(firstNameIsLate && count < 2) { shown = last }
            return
        }
        // Pages plays the alert sound for a function key (measured).
        if (Int(posted.code) == kVK_F18) { sounds += 1 }
        if [.left, .right].contains(posted.asArrow) { moves += 1 }
        if count == otherProgramBefore {
            pasteboard.clearContents()
            pasteboard.setString("other", forType: .string)
        }
        guard let key = try PagesKeys.read(posted)?.asArrow, !isDropped() else { return }
        switch key {
        case .left: move(-1)
        case .right: if selected > 0 { selected = 0 } else { move(1) }
        case .shiftLeft, .shiftRight: hasShownASelection = true
        case .copy:
            guard selected > 0 else { return }
            let text = String(chars[(caret - selected)..<caret].map(\.c))
            pagesCopy(rich: text, plain: text, pdf: Doc.old.data, to: pasteboard, atOnce: true)
        case .backspace where selected > 0:
            // Pages' smart delete takes a space before it too (measured).
            removeSelected()
            if caret > 0, chars[caret - 1].c == " " { caret -= 1; chars.remove(at: caret) }
            last = "Undo Typing"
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
    private func removeSelected() {
        chars.removeSubrange((caret - selected)..<caret)
        (caret, selected) = (caret - selected, 0)
    }
    private func put(_ text: String, shift: Double) {
        if selected > 0 { removeSelected() }
        chars.insert(contentsOf: text.map { Char(c: $0, shift: shift) }, at: caret)
        caret += text.count
        caretShift = shift
    }
    private func move(_ step: Int) {
        caret = min(max(caret + step, 0), chars.count)
        caretShift = before
    }

    func hasSelection(pid: pid_t) -> Bool? { selected > 0 }
    func lastAction(pid: pid_t) -> String? { shown == "" ? nil : shown }
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        caretShift = points
        return ("?", "\(points) pt (menu)")
    }

    func commit(_ pdf: EquationPDF = Doc.pdf) async throws {
        let editing = selected > 0 ? PDFReader.read(Doc.old.data)?.equation : nil
        let host = PagesHost(app: .current, editing: editing, target: editing == nil ? nil : .selection)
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
        #expect(doc.moves == 0) // #677
        #expect(doc.sounds == 0) // #676
        let i = text.index(text.startIndex, offsetBy: caret)
        #expect(doc.text == text[..<i] + "\u{200B}" + bringer + "\u{FFFC}\u{200B}" + text[i...])
        #expect(doc.chars.first { $0.c == "\u{FFFC}" }?.shift == -Doc.pdf.descent)
        // The text that comes next has no shift, now and after a move away and back.
        #expect(doc.caret == caret + 4)
        #expect(doc.caretShift == 0)
        #expect(doc.chars[doc.caret - 1].shift == 0)
    }

    /// Else the next commit waits 0.6 s for the keys of this one.
    @Test func noKeyWaitsAfterACommit() async throws {
        let doc = Doc("one", caret: 3)
        try await doc.commit()
        #expect(ClipboardLoan.on(doc.pasteboard).keysMayWait == false)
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
    @Test(arguments: 0..<5, ["Undo Typing", "Undo Paste"])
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
        doc.dropped = 2 // the first paste, the typed character, the paste
        await #expect(throws: PagesBridgeError.insertNotConfirmed) { try await doc.commit() }
        #expect(!doc.text.contains("\u{FFFC}"))
        #expect(doc.ofTheUser == "one two")
    }

    /// Pages pastes the text of another program and not the equation: an error, and no Backspace over that text.
    @Test func thePasteOfAnotherProgramIsNotTheEquation() async throws {
        let doc = Doc("one two", caret: 4)
        doc.otherProgramBefore = 2
        await #expect(throws: PagesBridgeError.otherTextPasted) { try await doc.commit() }
        #expect(doc.text.contains("other"))
    }

    /// File > Update, then a close with a change: the close replaces the equation, and puts in no second one.
    @Test func aCloseAfterAnUpdateReplacesTheEquation() async throws {
        let p = Paragraph("one two", caret: 4, rightToLeft: false)
        p.undoName = "Undo Typing"
        let host = PagesHost(app: .current, editing: nil, target: nil)
        host.keys = p
        host.selection = p
        host.shifter = p
        host.pasteName = PagesHost.PasteName()
        host.keyboardHold = FakeHold()
        host.dialogs = FakeDialogs()
        host.textCaret = FakeCaret()
        host.pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
        defer { host.pasteboard.releaseGlobally() }
        p.pasteboard = host.pasteboard
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.pagesIsFront = { true }
        host.activator = {}
        host.keysTimeout = 0.2
        ClipboardLoan.on(host.pasteboard).quiet = .zero
        for text in ["x", "y", "z"] {
            let pdf = try PDFWriter.make(Equation(root: Slot(text: text)))
            try await host.commit(pdf)
            #expect(p.picture == pdf.data)
            #expect(p.text.filter { $0 == "\u{FFFC}" }.count == 1, "\(text): \(String(p.text).debugDescription)")
        }
        #expect(p.sounds == 0)
        // After the equation, the one U+200B of the app, and no more after each close.
        #expect(String(p.text).components(separatedBy: "\u{FFFC}")[1] == "\u{200B}two")
        #expect(String(p.text.filter { !"\u{200A}\u{200B}\u{FFFC}".contains($0) }) == "one two")
    }

    /// The user has selected the old equation as text.
    private func edit() -> Doc {
        let doc = Doc("one \u{FFFC}\u{200B}two", caret: 6)
        doc.selected = 2
        return doc
    }

    @Test func anEditOfASelectionKeepsTheSpaceBeforeIt() async throws {
        let doc = edit()
        try await doc.commit()
        #expect(doc.text == "one \u{200B}\u{200B}\u{FFFC}\u{200B}two")
        #expect(doc.chars.first { $0.c == "\u{FFFC}" }?.shift == -Doc.pdf.descent)
        #expect(!doc.hasShownASelection && doc.sounds == 0 && doc.caretShift == 0)
    }

    /// A lost key in an edit: no text of the user goes, and an edit with no error has the one new equation at its height.
    @Test(arguments: 0..<6, ["Undo Typing", "Undo Paste"]) func aLostKeyInAnEdit(key: Int, before: String) async throws {
        let doc = edit()
        (doc.last, doc.shown) = (before, before)
        doc.dropped = key
        var stopped = false
        do { try await doc.commit() } catch { stopped = true }
        #expect(doc.ofTheUser == "one two", "key \(key)")
        if !stopped, !doc.hasShownASelection {
            #expect(doc.chars.filter { $0.c == "\u{FFFC}" }.map(\.shift) == [-Doc.pdf.descent], "key \(key)")
        }
    }

    /// The Backspace of the last step is lost: the text that comes next is not lower.
    @Test func aLostLastKeyLeavesNoShiftAtTheCaret() async throws {
        let doc = Doc("one", caret: 3)
        doc.dropped = 3 // the first paste, the typed character, the paste, the Backspace
        await #expect(throws: PagesBridgeError.self) { try await doc.commit() }
        #expect(doc.text.contains("\u{FFFC}") && doc.caretShift == 0)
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
