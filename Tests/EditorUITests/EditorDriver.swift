// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import Testing
@testable import EditorUI

/// An editor off the screen that gets the key, mouse and menu events as the app gives them. The test needs
/// `.noVisibleWindows` and `.ownDefaults`.
@MainActor
struct EditorDriver {
    let controller: EditorWindowController
    let menu = MainMenu.make()
    let pasteboard = NSPasteboard(name: .init("mtr-test-\(UUID().uuidString)"))
    var view: EquationView { controller.equationView }
    var state: EditorState { view.state }
    var text: String { state.equation.linearText }

    init(_ equation: Equation? = nil, _ name: String = #function) {
        controller = EditorWindowController(host: StandaloneHost(pasteboard: pasteboard),
                                            settings: EditorSettings(defaults: testDefaults(name)))
        controller.bindMenuTargets(in: menu)
        controller.window!.makeFirstResponder(controller.equationView)
        controller.equationView.otherDevice = nil
        if let equation { controller.equationView.load(equation) }
    }

    /// As NSApplication: a key with Cmd or Control goes to the view, then to the menu, else to `keyDown`.
    func send(_ e: NSEvent) {
        if !e.modifierFlags.intersection([.command, .control]).isEmpty,
           view.performKeyEquivalent(with: e) || menu.performKeyEquivalent(with: e) { return }
        view.keyDown(with: e)
    }

    /// Types small letters and digits.
    func type(_ text: String) {
        for c in text { send(c.isNumber ? Keys.digit(c) : Keys.letter(c)) }
    }

    func cmd(_ c: Character) { send(c.isNumber ? Keys.digit(c, .command) : Keys.letter(c, .command)) }

    /// The key of the main menu alone, as with another window in front of the editor.
    func cmdInMenu(_ c: Character) { _ = menu.performKeyEquivalent(with: Keys.letter(c, .command)) }

    enum Key: UInt16 { case up = 126, down = 125, left = 123, right = 124, back = 51, enter = 36, tab = 48 }

    func press(_ keys: Key..., modifiers: KeyStroke.Modifiers = []) {
        let characters: [Key: String] = [.up: "\u{F700}", .down: "\u{F701}", .left: "\u{F702}", .right: "\u{F703}",
                                         .back: "\u{7F}", .enter: "\r", .tab: "\t"]
        for key in keys {
            let s = characters[key]!, isArrow = [.up, .down, .left, .right].contains(key)
            send(Keys.event(code: key.rawValue, modifiers, chars: s, ignoring: s, extraFlags: isArrow ? [.function, .numericPad] : []))
        }
    }

    func paste(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        cmd("v")
    }

    /// Chooses a menu item that is on.
    func choose(_ title: String) throws {
        let item = try #require(EditorWindowController.menuItems(menu).first { $0.title == title })
        #expect(controller.validateMenuItem(item))
        NSApplication.shared.sendAction(item.action!, to: controller, from: item)
    }

    /// The point in the view of an insertion point, in the middle of its slot.
    func point(_ c: Cursor) -> CGPoint {
        let f = view.row.frame(for: c.path)!
        return point(x: f.caretX[c.index], y: Double(f.rect.midY))
    }

    /// The point in the view of a point in the layout.
    func point(x: Double, y: Double) -> CGPoint {
        let o = view.baselineOrigin
        return CGPoint(x: o.x + CGFloat(x) * view.zoom, y: o.y + CGFloat(y) * view.zoom)
    }

    func click(_ p: CGPoint, _ flags: NSEvent.ModifierFlags = []) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let e = NSEvent.mouseEvent(with: type, location: view.convert(p, to: nil), modifierFlags: flags, timestamp: 0,
                                       windowNumber: controller.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            type == .leftMouseDown ? view.mouseDown(with: e) : view.mouseUp(with: e)
        }
    }

    func drag(from a: CGPoint, to b: CGPoint) {
        for (type, p) in [(NSEvent.EventType.leftMouseDown, a), (.leftMouseDragged, b), (.leftMouseUp, b)] {
            let e = NSEvent.mouseEvent(with: type, location: view.convert(p, to: nil), modifierFlags: [], timestamp: 0,
                                       windowNumber: controller.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            switch type {
            case .leftMouseDown: view.mouseDown(with: e)
            case .leftMouseDragged: view.mouseDragged(with: e)
            default: view.mouseUp(with: e)
            }
        }
    }

    static func at(_ index: Int, _ steps: (Int, Int)...) -> Cursor {
        Cursor(path: SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }), index: index)
    }
}
