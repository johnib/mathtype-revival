// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import Testing
@testable import EditorUI

// #265: while a modal dialog is up, Edit > Select All, Cut, Copy, Paste, Undo with its keys go
// to the dialog's text field, not to the equation.

extension ModalLoopTests {

@MainActor
@Test(.noVisibleWindows) func editMenuReachesTheFieldOfAModalDialog() throws {
    let app = NSApplication.shared
    let saved = app.mainMenu
    defer { app.mainMenu = saved }
    let menu = MainMenu.make()
    app.mainMenu = menu
    let c = EditorWindowController()
    c.equationView.insertText("xy", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.bindMenuTargets(in: menu)

    // Off every screen, invisible, and never key: the modal session orders it in, but it must
    // not show or take the keyboard from the app in front (#339).
    let panel = UnkeyablePanel(contentRect: NSRect(x: -30_000, y: -30_000, width: 200, height: 60),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.alphaValue = 0
    let field = NSTextField(frame: NSRect(x: 10, y: 10, width: 180, height: 22))
    field.stringValue = "#000000"
    panel.contentView!.addSubview(field)
    let edit = try #require(menu.item(withTitle: "Edit")?.submenu)
    let selectAll = try #require(edit.items.first { $0.action == #selector(NSText.selectAll(_:)) })
    // A modal session, as NSAlert.runModal starts one; begin/end does not block the test.
    let session = app.beginModalSession(for: panel)
    panel.setFrameOrigin(NSPoint(x: -30_000, y: -30_000)) // the session centers it
    defer { app.endModalSession(session); panel.orderOut(nil) }
    _ = app.runModalSession(session)
    panel.makeFirstResponder(field)
    #expect(!panel.isKeyWindow, "the test panel never becomes key (#339)")
    #expect(!NSScreen.screens.contains { $0.frame.intersects(panel.frame) }, "the test panel is off every screen (#339)")
    field.currentEditor()?.selectedRange = NSRange(location: 3, length: 0)
    #expect(app.modalWindow === panel)
    edit.update()
    #expect(selectAll.isEnabled, "Select All is enabled for the dialog's field")
    // What Cmd+A does: the main menu's key equivalent.
    #expect(menu.performKeyEquivalent(with: Keys.letter("a", .command)))
    let selected = field.currentEditor()?.selectedRange
    #expect(selected == NSRange(location: 0, length: 7), "Cmd+A selects the field's text: \(String(describing: selected))")
    #expect(c.equationView.state.selection == nil, "the equation is not selected")
    // Cut and Copy are on for the field's selection (not run here: they write the user's
    // clipboard); the items that act on the equation stay off while the dialog is up.
    edit.update()
    for action in [#selector(NSText.cut(_:)), #selector(NSText.copy(_:))] {
        let item = try #require(edit.items.first { $0.action == action })
        #expect(item.isEnabled, "\(action)")
    }
    let format = try #require(menu.item(withTitle: "Format")?.submenu)
    format.update()
    let alignLeft = try #require(format.items.first { $0.action == #selector(EquationView.alignLeft(_:)) })
    #expect(!alignLeft.isEnabled, "Format acts on the equation: off while the dialog is up")
    let file = try #require(menu.item(withTitle: "File")?.submenu)
    file.update()
    #expect(file.item(withTitle: MainMenu.updateTitle)?.isEnabled == false)
    // Undo goes to the dialog: Cmd+Z after typing in the field does not touch the equation.
    _ = menu.performKeyEquivalent(with: Keys.letter("z", .command))
    #expect(c.equationView.state.equation.linearText == "xy")
}

}

// These two say which window is modal, with no modal session: more sessions in one process can stop the main loop of the
// tests.

/// #600: the Save and the Open panel of macOS hold a view of another process. It answers none of the Edit actions itself:
/// it gives a target for them, which is no responder and does not declare the validation protocols.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func editMenuReachesTheTargetThatAPanelOfMacOSGives() throws {
    let e = EditorDriver(Equation(root: Slot(text: "xy")))
    let before = e.state
    let panel = UnkeyablePanel.offScreen(), remote = RemoteViewStandIn()
    panel.contentView!.addSubview(remote)
    e.controller.modalWindow = { panel }
    panel.makeFirstResponder(remote)
    let edit = try #require(e.menu.item(withTitle: "Edit")?.submenu)
    let keys: [Character?] = ["z", "y", nil, "x", "c", "v", "a"] // nil: Shift+Cmd+Z, which a test event cannot press
    let items = edit.items.filter { EditorWindowController.editActions.contains($0.action ?? Selector(("none"))) }
    #expect(items.count == keys.count)
    for (key, item) in zip(keys, items) {
        remote.target.done = []
        if let key { e.cmdInMenu(key) } else { edit.performActionForItem(at: edit.index(of: item)) }
        #expect(remote.target.done == [NSStringFromSelector(item.action!)], "\(item.title)")
        #expect(remote.target.sender === item)
    }
    // On and off as that target says.
    edit.update()
    #expect(items.allSatisfy { $0.isEnabled })
    remote.target.off = [Selector(("undo:")), #selector(NSText.cut(_:))]
    edit.update()
    #expect(items.filter { !$0.isEnabled }.map(\.title) == ["Undo", "Cut"])
    // It gives no target, as when no name is being typed.
    remote.hasTarget = false
    edit.update()
    #expect(items.allSatisfy { !$0.isEnabled })
    // What acts on the equation is off, and the other process does not get a question for each item.
    remote.hasTarget = true
    remote.asked = []
    let format = try #require(e.menu.item(withTitle: "Format")?.submenu)
    format.update()
    #expect(format.items.allSatisfy { !$0.isEnabled || $0.hasSubmenu } && remote.asked.isEmpty)
    #expect(e.state == before)
}

/// The Colors panel of macOS works while a dialog is up. When it has the keyboard, the keys are for its field.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func editMenuGoesToThePanelWithTheKeyboardOverADialog() throws {
    let e = EditorDriver(Equation(root: Slot(text: "xy")))
    let dialog = UnkeyablePanel.offScreen(), colors = UnkeyablePanel.offScreen()
    func field(_ text: String, in panel: NSPanel) -> NSTextField {
        let f = NSTextField(frame: NSRect(x: 10, y: 10, width: 180, height: 22))
        f.stringValue = text
        panel.contentView!.addSubview(f)
        panel.makeFirstResponder(f)
        f.currentEditor()?.selectedRange = NSRange(location: 0, length: 0)
        return f
    }
    let hex = field("#000000", in: dialog), red = field("255", in: colors)
    e.controller.modalWindow = { dialog }
    dialog.makeFirstResponder(hex)
    hex.currentEditor()?.selectedRange = NSRange(location: 0, length: 0)
    // A window that does not work while the dialog is up does not count, such as the editor.
    e.controller.keyWindow = { colors }
    e.cmdInMenu("a")
    #expect(hex.currentEditor()?.selectedRange.length == 7 && red.currentEditor()?.selectedRange.length == 0)
    hex.currentEditor()?.selectedRange = NSRange(location: 0, length: 0)
    colors.worksWhenModal = true
    e.cmdInMenu("a")
    #expect(red.currentEditor()?.selectedRange.length == 3 && hex.currentEditor()?.selectedRange.length == 0)
    // No field in it has the keyboard: not the field of the dialog.
    colors.makeFirstResponder(nil)
    let edit = try #require(e.menu.item(withTitle: "Edit")?.submenu)
    edit.update()
    #expect(edit.items.first { $0.title == "Select All" }?.isEnabled == false)
}

/// #601: a text field writes the name of its last step into the menu items. The editor has the plain names.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func undoAndRedoHaveTheirPlainNamesAfterADialog() throws {
    let e = EditorDriver(Equation(root: Slot(text: "xy")))
    let edit = try #require(e.menu.item(withTitle: "Edit")?.submenu)
    let items = edit.items.filter { [Selector(("undo:")), Selector(("redo:"))].contains($0.action) }
    let plain = ["Undo", "Redo", "Redo"]
    func titles() -> [String] { edit.update(); return items.map(\.title) }
    #expect(titles() == plain)
    let dialog = UnkeyablePanel.offScreen(), field = NSTextField(frame: NSRect(x: 10, y: 10, width: 180, height: 22))
    dialog.contentView!.addSubview(field)
    dialog.makeFirstResponder(field)
    let text = try #require(field.currentEditor() as? NSTextView), undo = try #require(text.undoManager)
    text.insertText("12", replacementRange: NSRange(location: NSNotFound, length: 0))
    undo.setActionName("Paste")
    e.controller.modalWindow = { dialog }
    #expect(titles() == ["Undo Paste", "Redo", "Redo"], "in the field")
    e.controller.modalWindow = { nil }
    #expect(titles() == plain)
    e.controller.modalWindow = { dialog }
    undo.undo()
    #expect(titles() == ["Undo", "Redo Paste", "Redo Paste"])
    // The next editor.
    e.controller.unbindMenuTargets(in: e.menu)
    let next = EditorWindowController(settings: EditorSettings(defaults: testDefaults("next")))
    next.bindMenuTargets(in: e.menu)
    #expect(titles() == plain)
    // A panel of macOS gives the names of its field, and then no target.
    let panel = UnkeyablePanel.offScreen(), remote = RemoteViewStandIn()
    panel.contentView!.addSubview(remote)
    panel.makeFirstResponder(remote)
    next.modalWindow = { panel }
    remote.target.titles = "Typing"
    #expect(titles() == ["undo: Typing", "redo: Typing", "redo: Typing"])
    remote.hasTarget = false
    #expect(titles() == plain)
    remote.hasTarget = true
    _ = titles()
    next.modalWindow = { nil }
    #expect(titles() == plain)
}

/// As the view of another process in an NSSavePanel (NSRemoteView): the target comes from `supplementalTarget`.
private final class RemoteViewStandIn: NSView {
    let target = RemoteTargetStandIn()
    var hasTarget = true
    var asked: [Selector] = []

    override var acceptsFirstResponder: Bool { true }
    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        asked.append(action)
        return hasTarget && target.responds(to: action) ? target : super.supplementalTarget(forAction: action, sender: sender)
    }
}

/// As its NSFakeServiceResponder: an NSObject with `validateMenuItem:` but without the protocol.
@MainActor
private final class RemoteTargetStandIn: NSObject {
    var done: [String] = []
    weak var sender: AnyObject?
    var off: Set<Selector> = []

    private func note(_ action: String, _ sender: Any?) { done.append(action); self.sender = sender as AnyObject? }
    @objc func undo(_ sender: Any?) { note("undo:", sender) }
    @objc func redo(_ sender: Any?) { note("redo:", sender) }
    @objc func cut(_ sender: Any?) { note("cut:", sender) }
    @objc func copy(_ sender: Any?) { note("copy:", sender) }
    @objc func paste(_ sender: Any?) { note("paste:", sender) }
    @objc func selectAll(_ sender: Any?) { note("selectAll:", sender) }
    /// The name that it writes into the items (nil: none).
    var titles: String?
    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if let titles { item.title = "\(item.action!) \(titles)" }
        return !off.contains(item.action!)
    }
}

/// A panel that cannot become key, so a test's modal session cannot take the keyboard (#339).
private final class UnkeyablePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    static func offScreen() -> UnkeyablePanel {
        let p = UnkeyablePanel(contentRect: NSRect(x: -30_000, y: -30_000, width: 200, height: 60),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.alphaValue = 0
        return p
    }
}
