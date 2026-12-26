// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import MathCore
import MathExport
import Testing
@testable import EditorUI
@testable import PagesBridge

// #376: in a right-to-left paragraph (Hebrew) the equation sat too high. The commit selects the
// picture with keys; the arrow keys move on the screen, so in a right-to-left paragraph
// Shift+Left selected the character after the caret, and the Baseline Shift missed the picture.

/// One paragraph of a Pages document, in text order, with the caret or a selection. The arrow
/// keys move on the screen, as in Pages: in a right-to-left paragraph Left goes forward in the
/// text. Control+B / Control+F (with Shift: extend) go back and forward in the text, as the
/// standard macOS key bindings say (moveBackward:, moveForward:).
@MainActor
final class Paragraph: TextSending, SelectionReading, LastActionReading, BaselineShifting {
    var text: [Character]
    let rightToLeft: Bool
    /// The fixed end of the selection, and the moving end (the caret when they are equal).
    var anchor: Int
    var focus: Int
    /// The clipboard's characters, put in by Cmd+V.
    var clipboard: [Character] = ["\u{FFFC}", "\u{200B}"]
    /// Where Cmd+C goes, and the picture that Cmd+V put in.
    var pasteboard: NSPasteboard?
    var picture: Data?
    /// What each Baseline Shift step had selected.
    var shifted: [(step: String, selected: String)] = []

    init(_ text: String, caret: Int, rightToLeft: Bool) {
        self.text = Array(text)
        self.rightToLeft = rightToLeft
        anchor = caret
        focus = caret
    }

    var selection: Range<Int> { min(anchor, focus)..<max(anchor, focus) }
    var selectedText: String { String(text[selection]) }

    /// Edit > Undo has a name: a new equation goes in with no selection (#673). nil: it cannot be read.
    var undoName: String?
    var sounds = 0
    func lastAction(pid: pid_t) -> String? { undoName }
    func type(_ text: String) throws {
        replaceSelection(with: Array(text))
        if undoName != nil { undoName = "Undo Typing" }
    }

    /// How many events came that are for no command.
    var withoutCommand = 0

    /// An event of the real `KeySender`.
    func get(_ event: CGEvent) {
        guard event.type == .keyDown else { return }
        if let key = PagesKeys.command(of: event, on: .current) { handle(key) }
        else { withoutCommand += 1 }
    }

    // KeySending: what Pages does with each key.
    func send(_ key: KeySender.Key) throws {
        if Int(key.code) == kVK_F18 { sounds += 1 }
        if let key = try PagesKeys.read(key) { handle(key) }
    }

    private func handle(_ key: KeySender.Key) {
        let shift = key.flags.contains(.maskShift)
        switch (Int(key.code), key.flags.contains(.maskControl)) {
        case (kVK_LeftArrow, false): move(rightToLeft ? 1 : -1, extend: shift)
        case (kVK_RightArrow, false): move(rightToLeft ? -1 : 1, extend: shift)
        case (kVK_ANSI_B, true): move(-1, extend: shift)
        case (kVK_ANSI_F, true): move(1, extend: shift)
        case (kVK_ANSI_V, false) where key.flags.contains(.maskCommand):
            if undoName != nil { undoName = "Undo Paste" }
            if let new = pasteboard?.data(forType: .pdf) {
                picture = new
                replaceSelection(with: clipboard)
            } else {
                replaceSelection(with: Array(pasteboard?.string(forType: .string) ?? ""))
            }
        case (kVK_ANSI_C, false) where key.flags.contains(.maskCommand):
            if let pasteboard, !selection.isEmpty { pagesCopy(rich: selectedText, plain: "", pdf: picture, to: pasteboard) }
        case (kVK_Delete, false):
            if selection.isEmpty, focus > 0 { anchor = focus - 1 }
            replaceSelection(with: [])
            if undoName != nil { undoName = "Undo Typing" }
        default: break
        }
    }

    /// A move by one character in text order; without `extend`, a selection collapses to its
    /// end on that side (as Pages does: Left on a selection goes to its left end on screen).
    private func move(_ step: Int, extend: Bool) {
        if extend {
            focus = min(max(focus + step, 0), text.count)
        } else if !selection.isEmpty {
            focus = step < 0 ? selection.lowerBound : selection.upperBound
            anchor = focus
        } else {
            focus = min(max(focus + step, 0), text.count)
            anchor = focus
        }
    }

    private func replaceSelection(with chars: [Character]) {
        let r = selection
        text.replaceSubrange(r, with: chars)
        anchor = r.lowerBound + chars.count
        focus = anchor
    }

    // SelectionReading
    func hasSelection(pid: pid_t) -> Bool? { !selection.isEmpty }
    var canRead: Bool { true }

    // BaselineShifting: records what the shift would go on.
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        shifted.append(("apply \(points)", selectedText))
        return ("0 pt", "\(points) pt")
    }
    func reset(pid: pid_t) throws -> String {
        shifted.append(("reset", selectedText))
        return "0 pt"
    }
}

@MainActor
private func commit(into p: Paragraph, target: PagesHost.Target? = nil, selectedLength: Int = 1,
                    keys: (any KeySending)? = nil) async throws {
    let host = PagesHost(app: .current, editing: target == nil ? nil : Equation(root: Slot(text: "x")),
                         target: target, selectedLength: selectedLength)
    host.keys = keys ?? p
    host.selection = p
    host.shifter = p
    host.keyboardHold = FakeHold()
    host.dialogs = FakeDialogs()
    host.textCaret = FakeCaret()
    host.pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { host.pasteboard.releaseGlobally() }
    host.isTrusted = { true }
    host.isRunning = { _ in true }
    host.pagesIsFront = { true }
    host.activator = {}
    host.keysTimeout = 0.2
    p.pasteboard = host.pasteboard
    if target != nil { p.picture = try PDFWriter.make(Equation(root: Slot(text: "x"))).data } // the old one
    try await host.commit(try PDFWriter.make(Equation(root: Slot(text: "y"))))
}

/// #530, #529: an insert is the same with each keyboard layout. With a Hebrew one it stopped with MTR-403, and
/// with Dvorak Pages got Cmd+J and Cmd+K.
@MainActor
@Test(.noRealTime, arguments: ["US", "ABC", "Hebrew", "Hebrew-PC", "Hebrew-QWERTY", "Russian", "Greek", "Arabic",
                  "Dvorak", "DVORAK-QWERTYCMD", "Dvorak-Left", "Colemak", "French", "Turkish"])
func anInsertWorksOnTheLayout(_ name: String) async throws {
    let layout = try #require(MacLayouts.all[name])
    for rightToLeft in [false, true] {
        let p = Paragraph("abcdef", caret: 3, rightToLeft: rightToLeft)
        let input = FakeInput()
        input.onPost = { p.get($0) }
        try await LiveSystem.$testInput.withValue(input) {
            try await KeyLayout.$testLayout.withValue(layout) { try await commit(into: p, keys: KeySender()) }
        }
        #expect(p.text == Array("abc\u{FFFC}\u{200B}def"))
        #expect(p.shifted.last?.selected == "\u{FFFC}", "the shift is on the picture")
        #expect(p.selection == 5..<5)
        #expect(input.posted.allSatisfy { $0.pid == NSRunningApplication.current.processIdentifier })
        // The keys for the menus: after the paste, and after each event with a string.
        #expect((p.withoutCommand > 1) == !layout.typesLatinLetters)
    }
}

/// The picture and its U+200B go in at the caret; the shift goes on the picture alone, and the caret ends after the U+200B, in a left-to-right and in a
/// right-to-left paragraph.
@MainActor
@Test(.noRealTime, arguments: [false, true])
func theShiftGoesOnThePictureInBothDirections(rightToLeft: Bool) async throws {
    // "abc|def" or Hebrew "אבג|דהו": the caret after the third letter.
    let p = Paragraph(rightToLeft ? "אבגדהו" : "abcdef", caret: 3, rightToLeft: rightToLeft)
    try await commit(into: p)
    let picture = "\u{FFFC}", zw = "\u{200B}"
    #expect(p.text == Array((rightToLeft ? "אבג" : "abc") + picture + zw + (rightToLeft ? "דהו" : "def")))
    #expect(p.shifted.map(\.step) == ["apply -\(try PDFWriter.make(Equation(root: Slot(text: "y"))).descent)"])
    #expect(p.shifted.last?.selected == picture, "the Baseline Shift goes on the picture")
    #expect(p.selection == 5..<5, "the caret is after the U+200B in the text")
}

/// Edit again: the old picture and its U+200B are selected as text. The new picture goes over them,
/// in both directions.
@MainActor
@Test(.noRealTime, arguments: [false, true])
func editAgainReplacesTheSelectedPictureInBothDirections(rightToLeft: Bool) async throws {
    let p = Paragraph(rightToLeft ? "אבג\u{FFFC}\u{200B}דהו" : "abc\u{FFFC}\u{200B}def", caret: 3, rightToLeft: rightToLeft)
    p.focus = 5 // the old picture and its U+200B selected
    try await commit(into: p, target: .selection, selectedLength: 2)
    #expect(p.text == Array((rightToLeft ? "אבג" : "abc") + "\u{FFFC}\u{200B}" + (rightToLeft ? "דהו" : "def")))
    #expect(p.shifted.last?.selected == "\u{FFFC}", "the Baseline Shift goes on the new picture")
    #expect(p.selection == 5..<5)
}
