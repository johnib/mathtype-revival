import AppKit
import MathCore
import Testing
@testable import EditorUI

/// #86: `swift test` puts no window, sheet, popup or alert on the screen. Each path that shows
/// one goes through the presenter, and the suite trait fails a test that leaves a window visible.
@Suite(.noVisibleWindows) struct PresentationTests {}

extension PresentationTests {

@MainActor
private func settings(_ name: String = #function) -> EditorSettings {
    let suite = "MTRTests.\(name)"
    UserDefaults().removePersistentDomain(forName: suite)
    return EditorSettings(defaults: UserDefaults(suiteName: suite)!)
}

@MainActor
@Test func editorWindowSheetsPopupsAndAlertsStayOffTheScreen() throws {
    let p = NoVisibleWindows.presenter
    let pb = NSPasteboard(name: .init("mtr-test-\(UUID())"))
    defer { pb.releaseGlobally() }
    let c = EditorWindowController(host: StandaloneHost(pasteboard: pb),
                                   settings: settings())
    let window = try #require(c.window)
    c.showWindow(nil)
    #expect(p.shown.contains { $0 === window })
    #expect(c.isOpen)

    // A sheet on the editor window (Size > Other…).
    c.equationView.insertText("ab", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.otherSize(nil)
    let dialog = try #require(c.openDialog)
    #expect(p.sheets.contains { $0 === dialog.panel })
    #expect(!window.isVisible && !dialog.panel.isVisible)
    (dialog as? OtherSizeDialog)?.pressOK()

    // A dialog with no window.
    let sizes = DefineSizesDialog(settings: settings("\(#function).sizes"))
    sizes.show(on: nil)
    #expect(p.shown.contains { $0 === sizes.panel })
    #expect(!sizes.panel.isVisible)
    sizes.pressOK()

    // A palette popup.
    let toolbar = try #require(c.paletteToolbar)
    toolbar.buttons[0].onOpen?(toolbar.buttons[0])
    let popup = try #require(toolbar.openPopup)
    #expect(p.children.contains { $0 === popup })
    #expect(!popup.isVisible)
    toolbar.closePopup()
    #expect(toolbar.openPopup == nil) // dismiss works on a popup that was never on the screen

    // The matrix alert (Control+M, N) answers Cancel.
    let before = p.alerts.count
    #expect(MatrixDialog.run(MatrixSpec(rows: 2, columns: 2)) == nil)
    #expect(p.alerts.count == before + 1)

    window.close()
    #expect(!c.isOpen)
    #expect(NoVisibleWindows.visibleWindows().isEmpty)
}
}
