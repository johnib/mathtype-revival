// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
@testable import EditorUI
import MathCore
import MathExport
import Testing
@testable import PagesBridge

/// The clipboard has a copy from another device (Universal Clipboard). Its content comes only when a
/// program reads it, and the read waits. The app never reads it itself before it is here (#484).
@Suite(.noVisibleWindows, .noRealTime) struct OtherDeviceTests {}

private let mark = ClipboardMarks.fromAnotherDevice

/// The other device: it gives its content when it is read, and counts the reads that it was not ready for.
private final class Phone: NSObject, NSPasteboardItemDataProvider {
    var isHere = false
    var readsTooEarly = 0
    func pasteboard(_ pb: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        if !isHere { readsTooEarly += 1 }
        item.setData(type == mark ? Data() : Data("PHONE".utf8), forType: type)
    }

    @MainActor
    func copy(to pb: NSPasteboard, _ types: [NSPasteboard.PasteboardType] = [.string, .init("com.example.b")]) {
        let item = NSPasteboardItem()
        item.setDataProvider(self, forTypes: types)
        item.setData(Data(), forType: mark)
        pb.clearContents()
        pb.writeObjects([item])
    }
}

/// The app with its fake Pages, and the process that brings the content.
@MainActor
private final class Fixture {
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    let phone = Phone()
    let keys = FakeKeys(), selection = FakeSelection()
    let host: PagesHost
    let equation: EquationPDF
    var state = ClipboardFetch.State.running
    var starts = 0, stops = 0
    var clipboard: String? { pb.string(forType: .string) }
    var loan: ClipboardLoan { .on(pb) }

    init(_ target: PagesHost.Target? = nil) throws {
        equation = try PDFWriter.make(Equation(root: Slot(text: "x")))
        host = PagesHost(app: .current, editing: target.map { _ in Equation(root: Slot(text: "x")) }, target: target)
        host.keys = keys
        host.selection = selection
        host.shifter = NoShift()
        host.keyboardHold = FakeHold()
        host.dialogs = FakeDialogs()
        host.textCaret = FakeCaret()
        host.pasteboard = pb
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.pagesAnswers = { _ in true }
        host.pagesIsFront = { true }
        host.activator = {}
        host.pasteSettle = 0
        loan.quiet = .zero
        loan.fetch = { [unowned self] _ in
            starts += 1
            state = .running
            return ClipboardFetch(state: { [unowned self] in state }, stop: { [unowned self] in stops += 1 })
        }
        let last = LastPaste()
        keys.onSend = { [unowned self] key in
            selection.keySent(key)
            last.keySent(key, pb)
            guard key == .copy else { return }
            if last.equations > 0 || last.isMark { last.copy(to: pb) } else { pagesCopy(rich: "\u{FFFC}\u{200B}", plain: " ", pdf: equation.data, to: pb) }
        }
    }

    func comes() { phone.isHere = true; state = .done }

    /// A commit with no real time. `pause` runs in each pause of a wait, with its number.
    func commit(pause: @escaping @MainActor (Int) -> Void) async throws {
        try await FreeTime.$clock.withValue(LateClock(late: .zero, onPause: pause)) { try await host.commit(equation) }
    }
}

private struct NoShift: BaselineShifting {
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) { ("0 pt", "0 pt") }
}

extension OtherDeviceTests {

/// The insert waits, then goes on. The content is back after it, with its mark, and the next insert has
/// nothing to wait for.
@MainActor
@Test func theContentIsThereAfterTheInsert() async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    f.phone.copy(to: f.pb)
    var keysAtTheEnd = -1
    try await f.commit { [unowned f] in if $0 == 50 { keysAtTheEnd = f.keys.sent.count; f.comes() } }
    #expect(keysAtTheEnd == 0) // nothing was sent in the wait
    #expect(f.keys.sent.contains(.paste))
    #expect(f.phone.readsTooEarly == 0)
    #expect(f.clipboard == "PHONE")
    #expect(f.pb.data(forType: .init("com.example.b")) == Data("PHONE".utf8))
    #expect(f.pb.types?.contains(mark) == true)
    try await f.host.commit(f.equation)
    #expect(f.starts == 1)
    #expect(f.clipboard == "PHONE")
}

/// A photo comes as a file. macOS does not take its address back from the app, so the insert stops before it
/// writes to the clipboard: also when the file is here, and when it comes in the wait for a text.
@MainActor
@Test(arguments: ["new", "here", "in the wait"])
func aFileFromTheOtherDeviceStopsTheInsert(_ when: String) async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    f.phone.copy(to: f.pb, when == "in the wait" ? [.string] : [.fileURL])
    if when == "here" { // the user pasted it in the editor before
        try await FreeTime.$clock.withValue(LateClock(late: .zero, onPause: { [unowned f] _ in f.comes() })) {
            try await ClipboardLoan.forThePaste.bring(f.pb)
        }
    }
    var count = f.pb.changeCount
    for _ in 1...2 {
        await #expect(throws: PagesBridgeError.clipboardHasAFile) {
            try await f.commit { [unowned f] in
                if $0 == 20, when == "in the wait" { f.phone.copy(to: f.pb, [.fileURL]); count = f.pb.changeCount }
                if $0 == 60 { f.comes() }
            }
        }
    }
    #expect(f.keys.sent.isEmpty)
    #expect(f.pb.changeCount == count)
    #expect(f.pb.types?.contains(.fileURL) == true)
    #expect(f.phone.readsTooEarly == 0)
    f.pb.clearContents()
    f.pb.setString("NEW", forType: .string)
    try await f.host.commit(f.equation)
    #expect(f.keys.sent.contains(.paste) && f.clipboard == "NEW")
}

/// A file that the user copied on this Mac is no problem: its address goes back.
@MainActor
@Test func aFileOfThisMacIsThereAfterTheInsert() async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    let file = URL(fileURLWithPath: #filePath)
    f.pb.clearContents()
    f.pb.writeObjects([file as NSURL])
    try await f.host.commit(f.equation)
    #expect((f.pb.readObjects(forClasses: [NSURL.self]) as? [URL])?.map(\.path) == [file.path])
}

/// It takes too long: a message, and nothing has changed. The read goes on, so a later close works.
@MainActor
@Test func aSlowDeviceStopsTheInsertAndLosesNothing() async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    f.phone.copy(to: f.pb)
    let count = f.pb.changeCount
    let clock = LateClock(late: .zero)
    await #expect(throws: PagesBridgeError.clipboardNotHere) {
        try await FreeTime.$clock.withValue(clock) { try await f.host.commit(f.equation) }
    }
    #expect(clock.passed < .seconds(4))
    #expect(f.keys.sent.isEmpty)
    #expect(f.pb.changeCount == count)
    #expect(f.phone.readsTooEarly == 0)
    #expect(f.stops == 0)
    f.comes()
    try await f.host.commit(f.equation)
    #expect(f.starts == 1)
    #expect(f.keys.sent.contains(.paste))
    #expect(f.clipboard == "PHONE")
}

/// The other device is gone: the same message each time, never a read here.
@MainActor
@Test func aDeviceThatIsGoneStopsTheInsert() async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    f.phone.copy(to: f.pb)
    for n in 1...2 {
        await #expect(throws: PagesBridgeError.clipboardNotHere) { try await f.commit { [unowned f] _ in f.state = .failed } }
        #expect(f.starts == n)
    }
    #expect(f.keys.sent.isEmpty)
    #expect(f.phone.readsTooEarly == 0)
}

/// The user copies something on this Mac in the wait: the insert goes on with that.
@MainActor
@Test func aCopyOnThisMacEndsTheWait() async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    f.phone.copy(to: f.pb)
    try await f.commit { [unowned f] in
        guard $0 == 20 else { return }
        f.pb.clearContents()
        f.pb.setString("NEW", forType: .string)
    }
    #expect(f.stops == 1)
    #expect(f.keys.sent.contains(.paste))
    #expect(f.phone.readsTooEarly == 0)
    #expect(f.clipboard == "NEW")
}

/// A copy of this Mac needs no process, and an insert has no wait for it.
@MainActor
@Test func aCopyOfThisMacIsReadAtOnce() async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    f.pb.clearContents()
    f.pb.setString("OLD", forType: .string)
    try await f.host.commit(f.equation)
    #expect(f.starts == 0)
    #expect(f.clipboard == "OLD")
}

/// It comes from the other device in the middle of a commit, at any key: it stays, and it is not read here.
@MainActor
@Test func aCopyThatComesDuringACommitStays() async throws {
    for n in 1... {
        let f = try Fixture(.selection)
        defer { f.pb.releaseGlobally() }
        f.pb.clearContents()
        f.pb.setString("OLD", forType: .string)
        f.selection.selected = true
        let pages = f.keys.onSend
        var came = false
        f.keys.onSend = { [unowned f] key in
            pages?(key)
            if f.keys.sent.count == n { came = true; SteppedPasteboard.finish(f.pb); f.phone.copy(to: f.pb) }
        }
        try? await f.host.commit(f.equation)
        guard came else { break }
        #expect(f.phone.readsTooEarly == 0, "after key \(n)")
        #expect(f.pb.types?.contains(mark) == true, "after key \(n)")
        f.phone.isHere = true
        #expect(f.clipboard == "PHONE", "after key \(n)")
    }
}

/// Cmd+E on a selection, and Insert as Pages Equation: the same wait.
@MainActor
@Test(arguments: [false, true])
func theOpenAndTheNativeInsertWaitToo(native: Bool) async throws {
    final class NoDialog: NativeEquationDialog {
        func insert(latex: String, pid: pid_t) async throws {}
        func cancel(pid: pid_t) {}
    }
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    f.phone.copy(to: f.pb)
    f.selection.selected = !native
    func run() async throws {
        if native { return try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: NoDialog()) }
        _ = try await PagesHost.editSelection(in: .current, keys: f.keys, pasteboard: f.pb, selection: f.selection,
                                              isTrusted: true, pagesAnswers: { _ in true })
    }
    await #expect(throws: PagesBridgeError.clipboardNotHere) {
        try await FreeTime.$clock.withValue(LateClock(late: .zero)) { try await run() }
    }
    #expect(f.keys.sent.isEmpty)
    #expect(f.phone.readsTooEarly == 0)
    f.comes()
    try await run()
    #expect(f.clipboard == "PHONE")
}

/// A copy from Pages on another device is the user's, not an answer to our Cmd+C.
@MainActor
@Test func aCopyInPagesOnAnotherDeviceIsNotOurs() throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    f.phone.copy(to: f.pb, [pagesType, .string])
    #expect(!PagesSelection.isFromPages(f.pb))
    pagesCopy(rich: "a", plain: "a", pdf: nil, to: f.pb, atOnce: true)
    #expect(PagesSelection.isFromPages(f.pb))
}

/// The editor with its equation "x", and a copy on the other device. The real wait.
@MainActor
private func editor(_ f: Fixture) -> EditorWindowController {
    let c = EditorWindowController(host: f.host)
    c.equationView.pasteboard = f.pb
    c.equationView.otherDevice = ClipboardLoan.forThePaste
    c.equationView.load(Equation(root: Slot(text: "x")))
    f.phone.copy(to: f.pb)
    return c
}

@MainActor
private func text(_ c: EditorWindowController) -> String {
    String(String.UnicodeScalarView(c.equationView.state.equation.root.items.compactMap { $0.char?.scalar }))
}

/// Cmd+V, with no real time. `pause` runs in each pause of the wait.
@MainActor
private func paste(_ c: EditorWindowController, pause: @escaping @MainActor (Int) -> Void = { _ in }) async {
    await FreeTime.$clock.withValue(LateClock(late: .zero, onPause: pause)) {
        c.equationView.paste(nil)
        await c.equationView.pasteWait?.value
    }
}

/// Edit > Paste in the editor (#495): the app goes on in the wait and says so, then the text comes. The next
/// paste has nothing to wait for.
@MainActor
@Test func thePasteInTheEditorWaitsForTheOtherDevice() async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    let c = editor(f)
    var inTheWait = ""
    await paste(c) { if $0 == 50 { inTheWait = c.statusLabel.stringValue; f.comes() } }
    #expect(inTheWait == EquationView.PasteNote.waits.text)
    #expect(f.phone.readsTooEarly == 0)
    #expect(text(c) == "xPHONE")
    #expect(c.statusLabel.stringValue == c.statusText)
    c.equationView.paste(nil)
    #expect(c.equationView.pasteWait == nil)
    #expect(text(c) == "xPHONEPHONE")
    #expect(f.starts == 1)
}

/// Too slow, or gone: a message in the status bar until the next change, and no read. After a slow one, a
/// second paste works.
@MainActor
@Test(arguments: [false, true])
func aPasteThatDoesNotComeSaysSo(isGone: Bool) async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    let c = editor(f)
    await paste(c) { _ in if isGone { f.state = .failed } }
    #expect(c.statusLabel.stringValue.contains("MTR-309"))
    #expect(text(c) == "x")
    #expect(f.phone.readsTooEarly == 0)
    #expect(f.stops == 0)
    if isGone {
        c.equationView.insertText("y", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(c.statusLabel.stringValue == c.statusText)
        return
    }
    f.comes()
    await paste(c)
    #expect(text(c) == "xPHONE")
    #expect(f.starts == 1)
}

/// The user goes on in the wait: a late paste would come at a wrong place, or replace a new selection.
@MainActor
@Test(arguments: ["type", "select", "TeX", "copy"])
func aLatePasteDoesNotTouchWhatTheUserDid(_ action: String) async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    let c = editor(f), view = c.equationView
    if action == "TeX" { view.workspacePreferences.allowTeXEntry = true }
    var after = view.state
    await paste(c) {
        if $0 == 10 {
            switch action {
            case "type": view.insertText("y", replacementRange: NSRange(location: NSNotFound, length: 0))
            case "select": view.selectAll(nil)
            case "TeX": view.insertText("\\", replacementRange: NSRange(location: NSNotFound, length: 0))
            default:
                f.pb.clearContents()
                f.pb.setString("NEW", forType: .string)
            }
            after = view.state
        }
        if $0 == 20 { f.comes() }
    }
    #expect(view.state == after)
    #expect(view.pasteNote == .changed)
    #expect(f.phone.readsTooEarly == 0)
    if action == "type" { // the content is here now
        view.paste(nil)
        #expect(text(c) == "xyPHONE")
        #expect(view.pasteNote == nil)
    }
}

/// Two times Cmd+V in the wait is one paste. A copy of this Mac is pasted at once, and the old wait ends.
@MainActor
@Test func theNextPasteTakesThePlaceOfTheOneThatWaits() async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    let c = editor(f), view = c.equationView
    try await FreeTime.$clock.withValue(LateClock(late: .zero)) {
        view.paste(nil)
        let first = try #require(view.pasteWait)
        view.paste(nil)
        let second = try #require(view.pasteWait)
        await first.value
        f.comes()
        await second.value
        #expect(text(c) == "xPHONE")
        #expect(f.starts == 1)

        f.phone.isHere = false
        f.phone.copy(to: f.pb)
        view.paste(nil)
        let third = try #require(view.pasteWait)
        f.pb.clearContents()
        f.pb.setString("NEW", forType: .string)
        view.paste(nil)
        #expect(text(c) == "xPHONENEW")
        await third.value
    }
    #expect(text(c) == "xPHONENEW")
    #expect(view.pasteNote == nil)
    #expect(f.phone.readsTooEarly == 0)
}

/// File > Update in the wait. The commit puts our equation on the clipboard: a late paste must not take it.
@MainActor
@Test func aCommitEndsThePasteThatWaits() async throws {
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    let c = editor(f), view = c.equationView
    try await FreeTime.$clock.withValue(LateClock(late: .zero) { if $0 == 20 { f.comes() } }) {
        view.paste(nil)
        let wait = try #require(view.pasteWait)
        c.updateHost(nil)
        #expect(view.pasteWait == nil)
        #expect(view.pasteNote == .changed)
        await wait.value
        await c.commitTask?.value
    }
    #expect(f.keys.sent.contains(.paste))
    #expect(text(c) == "x")
    #expect(f.clipboard == "PHONE")
    #expect(f.phone.readsTooEarly == 0)
}

/// The work of the process: it reads all content, and says when there is none.
@MainActor
@Test func theProcessReadsAllOfIt() throws {
    final class Counter: NSObject, NSPasteboardItemDataProvider {
        var read: Set<String> = []
        var hasData = true
        func pasteboard(_ pb: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
            read.insert(type.rawValue)
            if hasData { item.setData(Data("a".utf8), forType: type) }
        }
    }
    let f = try Fixture()
    defer { f.pb.releaseGlobally() }
    for hasData in [true, false] {
        let counter = Counter()
        counter.hasData = hasData
        f.pb.clearContents()
        f.pb.writeObjects((0..<2).map { n in
            let item = NSPasteboardItem()
            item.setDataProvider(counter, forTypes: [.init("com.example.a\(n)"), .init("com.example.b\(n)")])
            item.setData(Data(), forType: mark)
            return item
        })
        #expect(ClipboardFetch.readAll(f.pb.name.rawValue) == hasData)
        #expect(counter.read == ["com.example.a0", "com.example.b0", "com.example.a1", "com.example.b1"])
    }
}

/// The app turns both waits on, and only there.
@Test func theAppTurnsTheWaitsOn() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let live = try String(contentsOf: root.appending(path: "Sources/PagesBridge/LiveSystem.swift"), encoding: .utf8)
    let on = try #require(live.range(of: "func turnOn() {")), end = try #require(live.range(of: "/// Off:"))
    for line in ["ClipboardLoan.liveFetch = ClipboardFetch.start", "OtherDevice.live = ClipboardLoan.forThePaste"] {
        let at = try #require(live.range(of: line))
        #expect(on.upperBound < at.lowerBound && at.upperBound < end.lowerBound)
    }
}

/// The process must not be a second app: it ends before anything of the app starts.
@Test func theProcessEndsBeforeTheAppStarts() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let main = try String(contentsOf: root.appending(path: "Sources/MathTypeRevival/main.swift"), encoding: .utf8)
    let fetch = try #require(main.range(of: "exit(ClipboardFetch.readAll("))
    for start in ["LiveSystem.turnOn", "NSApplication.shared", "AppDelegate(settings"] {
        #expect(fetch.upperBound < (try #require(main.range(of: start))).lowerBound)
    }
}
}
