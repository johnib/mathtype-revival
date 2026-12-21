import AppKit
import MathCore
import Testing
@testable import EditorUI

@MainActor
private func zoomSettings(_ name: String) -> EditorSettings {
    let suite = "MTRTests.zoom.\(name)"
    UserDefaults().removePersistentDomain(forName: suite)
    return EditorSettings(defaults: UserDefaults(suiteName: suite)!)
}

/// #84: View > Zoom like MathType: 100% (Cmd+1), 200% (Cmd+2), 400% (Cmd+4), 800% (Cmd+8),
/// Other…; check marks; the status bar shows the zoom; the zoom is kept in user defaults.
@Suite(.noVisibleWindows) struct ZoomTests {}

extension ZoomTests {

@MainActor
private func zoomMenu(_ main: NSMenu) throws -> NSMenu {
    let view = try #require(main.item(withTitle: "View")?.submenu)
    return try #require(view.item(withTitle: MainMenu.zoomTitle)?.submenu)
}

@MainActor
@Test func viewMenuHasTheZoomLevelsOnCommandDigits() throws {
    let zoom = try zoomMenu(MainMenu.make())
    #expect(zoom.items.map(\.title) == ["100%", "200%", "400%", "800%", "Other…"])
    #expect(zoom.items.map(\.keyEquivalent) == ["1", "2", "4", "8", ""])
    for item in zoom.items.prefix(4) { #expect(item.keyEquivalentModifierMask == [.command], "\(item.title)") }
    #expect(zoom.items.prefix(4).map(\.tag) == [100, 200, 400, 800])
}

@MainActor
@Test func commandDigitsZoomTheEquationRulerAndStatusBar() throws {
    let c = EditorWindowController(settings: zoomSettings(#function))
    let menu = MainMenu.make()
    c.bindMenuTargets(in: menu)
    c.window?.makeFirstResponder(c.equationView)
    #expect(c.equationView.zoom == 2)
    #expect(c.statusLabel.stringValue.contains("Zoom: 200%    Color:"))
    for (key, percent) in [("4", 400), ("1", 100), ("8", 800), ("2", 200)] {
        let e = Keys.digit(Character(key), .command)
        // The equation view leaves Cmd+digit to the menu (only Cmd+9 is a template).
        #expect(!c.equationView.performKeyEquivalent(with: e), "Cmd+\(key)")
        #expect(menu.performKeyEquivalent(with: e), "Cmd+\(key)")
        #expect(c.equationView.zoom == CGFloat(percent) / 100, "Cmd+\(key)")
        #expect(c.ruler?.zoom == CGFloat(percent) / 100, "Cmd+\(key)")
        #expect(c.statusLabel.stringValue.contains("Zoom: \(percent)%"), "Cmd+\(key): \(c.statusLabel.stringValue)")
    }
}

@MainActor
@Test func zoomMenuChecksTheCurrentLevel() throws {
    let c = EditorWindowController(settings: zoomSettings(#function))
    let zoom = try zoomMenu(MainMenu.make())
    func checked() -> [String] { zoom.items.filter { _ = c.validateMenuItem($0); return $0.state == .on }.map(\.title) }
    #expect(checked() == ["200%"])
    c.setZoom(4)
    #expect(checked() == ["400%"])
    c.setZoom(3)
    #expect(checked() == ["Other…"])
}

@MainActor
@Test func zoomIsKeptInUserDefaults() {
    let settings = zoomSettings(#function)
    let c = EditorWindowController(settings: settings)
    c.setZoom(4)
    // The next editor and the next launch open at 400%.
    let again = EditorSettings(defaults: settings.defaults)
    #expect(again.zoom == 4)
    let next = EditorWindowController(settings: again)
    #expect(next.equationView.zoom == 4)
    #expect(next.ruler?.zoom == 4)
    #expect(next.statusLabel.stringValue.contains("Zoom: 400%    Color:"))
    // A value out of range in the defaults is not used.
    settings.defaults.set(50.0, forKey: EditorSettings.zoomKey)
    #expect(EditorSettings(defaults: settings.defaults).zoom == EditorSettings.defaultZoom)
}

@MainActor
@Test func otherZoomTakesAPercentFrom25To800() throws {
    let c = EditorWindowController(settings: zoomSettings(#function))
    c.otherZoom(nil)
    let d = try #require(c.openDialog as? OtherZoomDialog)
    #expect(d.field.stringValue == "200")
    // Out of range: beep, no change, and the dialog stays open with the field selected (#93).
    for bad in ["900", "10", "abc"] {
        d.field.stringValue = bad
        d.pressOK()
        #expect(c.openDialog === d, "\(bad)")
        #expect(d.field.currentEditor() != nil, "\(bad): the field is not selected")
        #expect(c.equationView.zoom == 2)
    }
    d.field.stringValue = "300"
    d.pressOK()
    #expect(c.openDialog == nil)
    #expect(c.equationView.zoom == 3)
    #expect(c.statusLabel.stringValue.contains("Zoom: 300%    Color:"))
    #expect(c.settings.zoom == 3)
}
}
