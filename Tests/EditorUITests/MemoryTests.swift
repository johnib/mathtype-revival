// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathExport
import Testing
@testable import EditorUI

/// A closed editor and its dialogs are released (#458). Weak references, not heap sizes: other
/// tests run in the same process at the same time.
@Suite(.noVisibleWindows, .ownDefaults) struct MemoryTests {}

/// Shows nothing and keeps nothing (`OffscreenPresenter` keeps each window it gets).
@MainActor
private final class ForgetfulPresenter: WindowPresenter {
    var onModal: ((NSAlert) -> Void)?
    func show(_ window: NSWindow) {}
    func releaseKeyboard(of window: NSWindow) {}
    func beginSheet(_ sheet: NSWindow, on parent: NSWindow) {}
    func showChild(_ child: NSWindow, of parent: NSWindow) {}
    func runModal(_ alert: NSAlert) -> NSApplication.ModalResponse { onModal?(alert); return .alertFirstButtonReturn }
}

/// Weak references, by name.
@MainActor
private final class Tracked {
    private struct Ref { let name: String; weak var object: AnyObject? }
    private var refs: [Ref] = []
    var names: Set<String> { Set(refs.map(\.name)) }

    func add(_ name: String, _ object: AnyObject?) throws {
        let there: AnyObject = try #require(object, "\(name) was never there")
        refs.append(Ref(name: name, object: there))
    }

    /// What is still alive, after the main queue had time to let go of it.
    func alive() async throws -> [String] {
        for _ in 0..<100 where refs.contains(where: { $0.object != nil }) { try await Task.sleep(for: .milliseconds(10)) }
        return refs.filter { $0.object != nil }.map(\.name)
    }
}

extension MemoryTests {

/// Opens an editor, types, runs `body`, closes, and waits for the commit. No `await` while the
/// presenter is replaced: other tests use theirs.
@MainActor
private func cycle(_ tracked: Tracked, fastInsert: Bool = false,
                   _ body: (EditorWindowController, ForgetfulPresenter) throws -> Void = { _, _ in }) async throws {
    var commit: Task<Void, Never>?
    let settings = EditorSettings(defaults: testDefaults(#function))
    try autoreleasepool {
        let presenter = ForgetfulPresenter(), before = Presentation.presenter
        Presentation.presenter = presenter
        defer { Presentation.presenter = before }
        let host = RecordingHost()
        let c = EditorWindowController(host: host, settings: settings, keepsHostInFront: fastInsert)
        try tracked.add("host", host)
        try tracked.add("controller", c)
        try tracked.add("window", c.window)
        try tracked.add("equation view", c.equationView)
        try tracked.add("toolbar", c.paletteToolbar)
        try tracked.add("scroll observer", c.scrollObserver)
        c.showWindow(nil)
        c.equationView.insertText("x+1", replacementRange: NSRange(location: NSNotFound, length: 0))
        try body(c, presenter)
        c.window?.performClose(nil)
        #expect(!c.isOpen)
        commit = c.commitTask
    }
    try #require(commit != nil, "the close must commit")
    await commit?.value
}

@MainActor
@Test(arguments: [false, true]) func aClosedEditorIsReleased(fastInsert: Bool) async throws {
    let tracked = Tracked()
    try await cycle(tracked, fastInsert: fastInsert)
    let alive = try await tracked.alive()
    #expect(alive.isEmpty, "still alive: \(alive)")
}

/// Format > Color > Other… and the Matrix dialog (alerts).
@MainActor
@Test(arguments: [true, false]) func anAlertDialogIsReleased(color: Bool) async throws {
    let tracked = Tracked()
    try await cycle(tracked) { c, presenter in
        var failure: Error?
        presenter.onModal = { alert in
            do {
                try tracked.add("alert", alert)
                try tracked.add("alert window", alert.window)
                try tracked.add("alert fields", alert.accessoryView)
            } catch { failure = error }
        }
        if color { c.equationView.otherColor(nil) } else { c.equationView.perform(EditorCommand.matrixDialog) }
        if let failure { throw failure }
    }
    #expect(tracked.names.contains("alert fields"))
    let alive = try await tracked.alive()
    #expect(alive.isEmpty, "still alive: \(alive)")
}

@MainActor
@Test(arguments: [#selector(EditorWindowController.defineStyles(_:)), #selector(EditorWindowController.defineSizes(_:)),
                  #selector(EditorWindowController.defineSpacing(_:))])
func aDefineDialogIsReleased(action: Selector) async throws {
    let tracked = Tracked()
    try await cycle(tracked) { c, _ in
        _ = c.perform(action, with: nil)
        let dialog = try #require(c.openDialog)
        try tracked.add("dialog", dialog)
        try tracked.add("panel", dialog.panel)
        dialog.pressOK()
    }
    let alive = try await tracked.alive()
    #expect(alive.isEmpty, "still alive: \(alive)")
}

/// Cmd+W with a palette open: the popup's event monitors stayed, one pair for each close.
@MainActor
@Test func closingTheEditorClosesAnOpenPalette() async throws {
    let tracked = Tracked()
    var popup: PalettePopup?
    try await cycle(tracked) { c, _ in
        let button = try #require(c.paletteToolbar?.buttons.first)
        button.onOpen?(button)
        popup = try #require(c.paletteToolbar?.openPopup)
        #expect(popup?.isOpen == true)
    }
    #expect(popup?.isOpen == false, "the event monitors of the popup stay until it is dismissed")
    popup?.dismiss()
    popup = nil
    let alive = try await tracked.alive()
    #expect(alive.isEmpty, "still alive: \(alive)")
}
}
