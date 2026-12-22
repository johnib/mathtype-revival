// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
@testable import EditorUI

// #382: in a dialog (an alert run modally), one Cmd+Z undid every edit since the dialog opened.
// In the running app AppKit closes undo groups after each event of NSApplication.run; a modal
// session's event loop does not, so every edit went into one group. Without a running app an
// undo manager closes its groups by run loop pass, and the bug hid. ModalUndo does the main
// loop's step in the modal mode.

extension ModalLoopTests {

/// As in the app: NSApplication runs (so AppKit, not the run loop, closes undo groups), a dialog
/// runs modally on top, and the user types, selects all, types and presses Cmd+Z.
@MainActor
@Test(.noVisibleWindows) func inTheRunningAppOneCmdZInADialogFieldUndoesTheLastEdit() throws {
    let app = NSApplication.shared
    let saved = app.mainMenu
    defer { app.mainMenu = saved }
    let menu = MainMenu.make()
    app.mainMenu = menu
    let c = EditorWindowController()
    c.bindMenuTargets(in: menu)
    ModalUndo.install()
    // A test runs in a main queue job, and a nested run loop does not run the main queue: a
    // run loop timer (performSelector afterDelay) starts the steps inside NSApplication.run.
    let out = RunResult(app: app, menu: menu)
    out.perform(#selector(RunResult.steps), with: nil, afterDelay: 0)
    app.run()
    #expect(out.running, "the test ran inside NSApplication.run")
    #expect(out.values == ["e", "qw", "#000000"], "one Cmd+Z undoes the last edit only: \(out.values)")
}

}

@MainActor
private final class RunResult: NSObject {
    let app: NSApplication
    let menu: NSMenu
    var running = false
    var values: [String] = []

    init(app: NSApplication, menu: NSMenu) {
        self.app = app
        self.menu = menu
    }

    @objc func steps() {
        running = app.isRunning
        values = editInADialog(app: app, menu: menu)
        app.stop(nil)
        // stop takes effect after the next event.
        app.postEvent(NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: true)
    }
}

/// A dialog's field in a modal session (off the screen, never key): Cmd+A, "qw", Cmd+A, "e",
/// then Cmd+Z twice, one event each. Returns the field after "e" and after each Cmd+Z.
@MainActor
private func editInADialog(app: NSApplication, menu: NSMenu) -> [String] {
    let panel = OffscreenUnkeyablePanel(contentRect: NSRect(x: -30_000, y: -30_000, width: 200, height: 60),
                                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.alphaValue = 0
    let field = NSTextField(frame: NSRect(x: 10, y: 10, width: 180, height: 22))
    field.stringValue = "#000000"
    panel.contentView!.addSubview(field)
    let session = app.beginModalSession(for: panel)
    panel.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
    defer { app.endModalSession(session); panel.orderOut(nil) }
    _ = app.runModalSession(session)
    panel.makeFirstResponder(field)
    var values: [String] = []
    func value() -> String { field.currentEditor()?.string ?? field.stringValue }
    func key(_ e: NSEvent) { panel.sendEvent(e); _ = app.runModalSession(session) }
    func menuKey(_ e: NSEvent) { _ = menu.performKeyEquivalent(with: e); _ = app.runModalSession(session) }
    menuKey(Keys.letter("a", .command))
    key(Keys.letter("q"))
    key(Keys.letter("w"))
    menuKey(Keys.letter("a", .command))
    key(Keys.letter("e"))
    values.append(value())
    menuKey(Keys.letter("z", .command))
    values.append(value())
    menuKey(Keys.letter("z", .command))
    values.append(value())
    return values
}

/// A panel that cannot become key, so the test's modal session cannot take the keyboard (#339).
private final class OffscreenUnkeyablePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
