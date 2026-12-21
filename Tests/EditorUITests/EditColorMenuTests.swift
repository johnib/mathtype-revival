import AppKit
import Foundation
import Testing
import MathCore
@testable import EditorUI

// #234: Format > Color > Edit Color Menu… (DL7): the colors of the menu, their names and order,
// and the default color for new equations.

@MainActor
private func fresh(_ name: String = #function) -> EditorSettings {
    let suite = "MTRTests.\(name)"
    UserDefaults().removePersistentDomain(forName: suite)
    return EditorSettings(defaults: UserDefaults(suiteName: suite)!)
}

@MainActor
@Test func colorMenuIsBuiltFromTheStoredList() throws {
    let settings = fresh()
    #expect(settings.menuColors.map(\.name) == ColorMenu.colors.map(\.name))
    let d = EditColorMenuDialog(settings: settings)
    d.show(on: nil)
    #expect(d.factoryButton.title == "Default Settings")
    // New… adds after the selected color; Edit… renames; Up / Down move; Remove takes it out.
    d.prompt = { _ in MenuColor(name: "Orange", color: EquationColor(red: 255, green: 128, blue: 0)) }
    d.select(1)
    d.newColor()
    #expect(d.colors.map(\.name).prefix(3) == ["Black", "Red", "Orange"])
    d.moveUp()
    #expect(d.colors.map(\.name).prefix(3) == ["Black", "Orange", "Red"])
    d.prompt = { c in MenuColor(name: "Amber", color: c.color) }
    d.editColor()
    #expect(d.colors[1].name == "Amber")
    d.moveDown()
    #expect(d.colors.map(\.name).prefix(3) == ["Black", "Red", "Amber"])
    d.select(d.colors.firstIndex { $0.name == "Yellow" }!)
    d.removeColor()
    #expect(!d.colors.contains { $0.name == "Yellow" })
    // Set as default: the color new equations start typing in.
    d.select(2)
    d.setAsDefault()
    d.pressOK()
    #expect(settings.menuColors.map(\.name) == ["Black", "Red", "Amber", "Green", "Blue", "Cyan", "Magenta"])
    #expect(settings.defaultEquationColor == EquationColor(red: 255, green: 128, blue: 0))
    #expect(EditorSettings(defaults: settings.defaults).menuColors.count == 7, "kept")

    // The menu, rebuilt when it opens, has the stored colors; an item applies its color.
    let menu = NSMenu()
    ColorMenuDelegate(settings: settings).menuNeedsUpdate(menu)
    #expect(menu.items.map { $0.isSeparatorItem ? "-" : $0.title }
            == ["Black", "Red", "Amber", "Green", "Blue", "Cyan", "Magenta", "-", "Other…", "Edit Color Menu…"])
    let c = EditorWindowController(settings: settings)
    #expect(c.equationView.state.typingAttributes.color == EquationColor(red: 255, green: 128, blue: 0),
            "a new equation types in the default color")
    c.equationView.setColorFromMenu(menu.item(withTitle: "Blue")!)
    c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(c.equationView.state.equation.root.items[0].char?.color == EquationColor(red: 0, green: 0, blue: 255))
    #expect(c.statusText.hasSuffix("Color: ■ Blue"))
    // Default Settings: the factory menu and black.
    d.show(on: nil)
    d.pressFactorySettings()
    d.pressOK()
    #expect(settings.menuColors.map(\.name) == ColorMenu.colors.map(\.name) && settings.defaultEquationColor == nil)
}
