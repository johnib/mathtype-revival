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
    /// A clipboard manager writes the same content again before this key.
    var managerBefore: Int?
    /// The user clicks while Pages handles the last paste.
    var clickAfterThePaste = false
    var otherAtTheMenus = false
    private(set) var clipboardAtTheEnd: String?
    private(set) var mouse = MouseState(presses: 0, isDown: false)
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
        looksAfterTheLastKey = 0
        if posted == .forTheMenus {
            if otherAtTheMenus {
                pasteboard.clearContents()
                pasteboard.setString("other", forType: .string)
            }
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
        if count == managerBefore {
            let all = (pasteboard.types ?? []).compactMap { t in pasteboard.data(forType: t).map { (t, $0) } }
            pasteboard.clearContents()
            for (type, data) in all { pasteboard.setData(data, forType: type) }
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
            if let shift = nativeShift {
                shown = last // Cmd+V updates the menus before the paste
                if native == .refused { return }
                // In an empty paragraph, Pages takes the style of the copy (measured).
                if chars.isEmpty { hasOtherStyle = true }
                put("\u{FFFC}", shift: shift)
                put("\u{200B}", shift: 0)
                last = "Undo Paste"
                return
            }
            let isPicture = pasteboard.data(forType: .pdf) != nil
            put(isPicture ? "\u{FFFC}\u{200B}" : pasteboard.string(forType: .string) ?? "", shift: before)
            last = "Undo Paste"
        default: break
        }
    }

    enum Native { case off, taken, refused }
    /// Pages takes its own format. Refused: it puts in nothing.
    var native = Native.off
    var hasOtherStyle = false
    /// The Baseline Shift in a copy in the format of Pages.
    private var nativeShift: Double? {
        guard let d = pasteboard.data(forType: .init("com.apple.iWork.TSPNativeData")),
              let at = d.range(of: Data([0x5A, 0x05, 0x75])) else { return nil }
        let bits = d[at.upperBound..<(at.upperBound + 4)].enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) }
        return Double(Float(bitPattern: bits))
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

    /// Pages draws after the last key, and a question takes long.
    var looksAfterTheLastKey = 0
    func hasSelection(pid: pid_t) -> Bool? { looksAfterTheLastKey += 1; return selected > 0 }
    func lastAction(pid: pid_t) -> String? {
        if clickAfterThePaste, shown == "Undo Paste" { mouse = MouseState(presses: 1, isDown: false) }
        return shown == "" ? nil : shown
    }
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
        defer {
            clipboardAtTheEnd = pasteboard.string(forType: .string)
            pasteboard.releaseGlobally()
        }
        host.mouse = { self.mouse }
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.pagesAnswers = { _ in true }
        host.pagesIsFront = { true }
        host.activator = {}
        host.keysTimeout = 0.1
        host.takesNativeCopy = native != .off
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

/// #682: one paste in the format of Pages.
@MainActor
@Suite struct OnePasteInsertTests {
    private var bringer: String { KeyLayout.hasRightToLeftKeyboard ? "\u{200A}" : "\u{200B}" }

    private func doc(_ text: String, caret: Int, before: String = "Undo Typing") -> Doc {
        let doc = Doc(text, caret: caret)
        doc.native = .taken
        (doc.last, doc.shown) = (before, before)
        return doc
    }

    @Test(arguments: [("", 0), ("teh", 3), ("one two", 4), ("one", 0)], ["Undo Typing", "Undo Paste"])
    func theEquationIsAtItsHeight(at: (text: String, caret: Int), before: String) async throws {
        let doc = doc(at.text, caret: at.caret, before: before)
        try await doc.commit()
        let i = at.text.index(at.text.startIndex, offsetBy: at.caret)
        #expect(doc.text == at.text[..<i] + bringer + "\u{FFFC}\u{200B}" + at.text[i...])
        #expect(doc.chars.filter { $0.shift != 0 } == [.init(c: "\u{FFFC}", shift: -Doc.pdf.descent)])
        #expect(doc.caret == at.caret + 3 && doc.caretShift == 0)
        #expect(doc.looksAfterTheLastKey == 0)
        #expect(!doc.hasShownASelection && doc.moves == 0 && doc.sounds == 0 && !doc.hasOtherStyle)
        #expect(ClipboardLoan.on(doc.pasteboard).keysMayWait == false)
    }

    /// The typed character, then the paste: no text of the user goes, and a commit with no error has put in one equation.
    @Test(arguments: 0..<4, ["Undo Typing", "Undo Paste"]) func aLostKey(n: Int, before: String) async throws {
        let (key, isEdit) = (n / 2, n % 2 == 1)
        let doc = isEdit ? doc("one \u{FFFC}\u{200B}two", caret: 6, before: before) : doc("one two", caret: 4, before: before)
        if isEdit { doc.selected = 2 }
        doc.dropped = isEdit ? key + 1 : key // an edit looks first, with Cmd+C
        var stopped = false
        do { try await doc.commit() } catch { stopped = true }
        #expect(doc.ofTheUser == "one two" && !doc.hasShownASelection)
        #expect(stopped == (key == 1 || before == "Undo Paste"))
        if !stopped { #expect(doc.chars.filter { $0.c == "\u{FFFC}" }.map(\.shift) == [-Doc.pdf.descent]) }
    }

    @Test func aLostEquationIsAnError() async throws {
        let doc = doc("one two", caret: 4)
        doc.dropped = 1
        await #expect(throws: PagesBridgeError.insertNotConfirmed) { try await doc.commit() }
        #expect(!doc.text.contains("\u{FFFC}") && doc.ofTheUser == "one two")
    }

    /// Pages does not take the data: an error, and the next commit goes in the other way.
    @Test func aRefusedCopyIsNotTriedAgain() async throws {
        let doc = doc("one two", caret: 4)
        doc.native = .refused
        await #expect(throws: PagesBridgeError.insertNotConfirmed) { try await doc.commit() }
        #expect(doc.pasteName.nativeFailed && doc.ofTheUser == "one two")
        let next = Doc("one two", caret: 4)
        (next.native, next.pasteName.nativeFailed) = (.refused, true)
        try await next.commit()
        #expect(next.text.contains("\u{FFFC}") && next.ofTheUser == "one two")
    }

    @Test func anotherProgramWrites() async throws {
        let doc = doc("one two", caret: 4)
        doc.otherProgramBefore = 1
        await #expect(throws: PagesBridgeError.otherTextPasted) { try await doc.commit() }
        #expect(!doc.text.contains("\u{FFFC}"))
    }

    /// The second equation in a row: the app sees the other copy before the paste, and nothing goes in.
    @Test func anotherProgramWritesBeforeASecondEquation() async throws {
        let doc = doc("one two", caret: 4, before: "Undo Paste")
        doc.otherAtTheMenus = true
        await #expect(throws: PagesBridgeError.otherTextPasted) { try await doc.commit() }
        #expect(doc.ofTheUser == "one two" && !doc.text.contains("\u{FFFC}"))
    }

    @Test func aClipboardManagerThatWritesItAgain() async throws {
        let doc = doc("one two", caret: 4)
        doc.pasteboard.clearContents()
        doc.pasteboard.setString("of the user", forType: .string)
        doc.managerBefore = 1
        try await doc.commit()
        #expect(doc.clipboardAtTheEnd == "of the user")
        #expect(doc.text.filter { $0 == "\u{FFFC}" }.count == 1)
    }

    @Test func aClickAtTheEndIsSeen() async throws {
        let doc = doc("one two", caret: 4)
        doc.clickAfterThePaste = true
        try? await doc.commit()
        #expect(doc.looksAfterTheLastKey > 0)
    }

    /// The PDF counts as the equation that can still come.
    @Test func aLatePasteIsKnown() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let loan = ClipboardLoan.on(pasteboard)
        loan.borrow()
        ClipboardMarks.write(try #require(PagesNativeCopy.content(for: Doc.pdf)), to: pasteboard, temporary: true)
        loan.wroteEquation()
        loan.sent(.paste, to: .init(isRunning: { true }, answers: { false }, mouse: { MouseState(presses: 0, isDown: false) }))
        #expect(loan.equationMayComeLate)
        loan.keysHandled()
        loan.giveBack()
    }

    @Test func anEditKeepsTheTextAroundIt() async throws {
        let doc = doc("one \u{FFFC}\u{200B}two", caret: 6)
        doc.selected = 2
        try await doc.commit()
        #expect(doc.text == "one \u{200B}\u{FFFC}\u{200B}two")
        #expect(!doc.hasShownASelection)
    }

    /// The copy is that of Pages but for the values: the same length, and none of the marks is left.
    @Test(arguments: ["x", "\\frac{a}{b}", "\\sqrt{x+\\frac{1}{y}}"]) func theCopyHasTheValues(tex: String) throws {
        var e = Equation()
        e.root.items = try #require(TeXReader.items(tex))
        let pdf = try PDFWriter.make(e)
        let all = try #require(PagesNativeCopy.content(for: pdf))
        func data(_ name: String) throws -> Data { try #require(all.first { $0.type.rawValue == "com.apple.iWork." + name }?.data) }
        let (text, about) = (try data("TSPNativeData"), try data("TSPNativeMetadata"))
        #expect(text.count == 4360 && about.count == 186)
        #expect(try data("TSPData.24") == pdf.data)
        for mark: Float in [-345.5, 1234.5, 2345.5] {
            let bytes = withUnsafeBytes(of: mark.bitPattern.littleEndian) { Data($0) }
            #expect(text.range(of: bytes) == nil && about.range(of: bytes) == nil)
        }
        #expect(about.range(of: Data(repeating: 0xAA, count: 20)) == nil)
    }

    @Test func onlyATestedVersion() {
        #expect(PagesNativeCopy.isTested(AppVersion("16.0")))
        for v in ["15.9", "16.1", "17.0"] { #expect(!PagesNativeCopy.isTested(AppVersion(v))) }
        #expect(!PagesNativeCopy.isTested(nil))
    }
}
