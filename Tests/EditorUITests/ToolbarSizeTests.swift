// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
@testable import EditorUI

// #249: Workspace Preferences > Toolbar size (M5 p.13: Small, Medium, Large; DM toolbar-sizes
// picture: palette buttons about 50, 68 and 85 px wide).

@MainActor
private func fresh(_ name: String = #function) -> EditorSettings {
    EditorSettings(defaults: testDefaults(name))
}

@Test(.noVisibleWindows, .ownDefaults) func toolbarSizesScaleTheButtons() {
    #expect(ToolbarSize.allCases.map(\.title) == ["Small", "Medium", "Large"])
    #expect(ToolbarSize.small.scale == 1)
    #expect(abs(ToolbarSize.medium.scale * 50 - 68) < 0.01 && abs(ToolbarSize.large.scale * 50 - 85) < 0.01)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func largeToolbarDrawsBiggerButtonsAndTheWindowMakesRoom() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    let toolbar = try #require(c.paletteToolbar)
    let small = toolbar.frame.height
    let button = try #require(toolbar.buttons.first)
    #expect(abs(toolbar.convert(button.bounds, from: button).width - 50) < 0.5)
    var w = settings.workspacePreferences
    w.toolbarSize = .large
    settings.setWorkspacePreferences(w)
    #expect(abs(toolbar.frame.height - small * 1.7) < 1, "\(toolbar.frame.height) vs \(small * 1.7)")
    // A button is 85 points wide on screen (in window coordinates).
    let inWindow = button.convert(button.bounds, to: nil)
    #expect(abs(inWindow.width - 85) < 0.5, "\(inWindow.width)")
    #expect(c.window!.minSize.width >= PaletteToolbarView.minimumWidth * 1.7 - 0.5)
    #expect(c.window!.frame.width >= PaletteToolbarView.minimumWidth * 1.7 - 0.5)
    // The dialog has the choice.
    let d = WorkspacePreferencesDialog(settings: settings)
    d.show(on: nil)
    #expect(d.toolbarSizePopup.titleOfSelectedItem == "Large")
    d.toolbarSizePopup.selectItem(withTitle: "Small")
    d.pressOK()
    #expect(abs(toolbar.frame.height - small) < 0.5)
}
