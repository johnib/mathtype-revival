// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
@testable import EditorUI

// #248, #574: the Colors panel of macOS closes with each dialog that has a color well. No test shows the panel.

/// The wells for which the panel closed while `body` ran. `exists`: the user opened the panel.
@MainActor
private func closes(exists: Bool = true, _ body: () throws -> Void) rethrows -> [[NSColorWell]] {
    let saved = (ColorsPanel.exists, ColorsPanel.hide)
    defer { (ColorsPanel.exists, ColorsPanel.hide) = saved }
    var out: [[NSColorWell]] = []
    ColorsPanel.exists = { exists }
    ColorsPanel.hide = { out.append($0) }
    try body()
    return out
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theColorsPanelClosesWithWorkspacePreferences() throws {
    let settings = EditorSettings(defaults: testDefaults(#function))
    for close in [{ $0.pressOK() }, { $0.pressCancel() }] as [@MainActor (DefineDialog) -> Void] {
        let d = WorkspacePreferencesDialog(settings: settings)
        d.show(on: nil)
        #expect(closes { d.pressFactorySettings() }.isEmpty, "the dialog is still open")
        #expect(closes { close(d) } == [[d.selectionWell, d.backgroundWell, d.emptySlotWell, d.spacesWell]])
        d.show(on: nil)
        #expect(closes(exists: false) { close(d) }.isEmpty, "never opened: no panel is made to close it")
    }
    // The editor closes with the dialog open (#565).
    let c = EditorWindowController(host: StandaloneHost(), settings: settings)
    c.showWindow(nil)
    c.workspacePreferences(nil)
    #expect(closes { c.closeWithoutCommit() }.count == 1)
}

@MainActor
@Test(.noVisibleWindows) func theColorsPanelClosesWithTheColorAlerts() {
    let p = NoVisibleWindows.presenter, red = EquationColor(red: 255, green: 0, blue: 0)
    defer { p.alertResponse = .alertSecondButtonReturn }
    for response in [NSApplication.ModalResponse.alertFirstButtonReturn, .alertSecondButtonReturn] {
        p.alertResponse = response
        #expect(closes { _ = EditColorMenuDialog.runPrompt(MenuColor(name: "Red", color: red)) }.map(\.count) == [1], "New… and Edit…")
        #expect(closes { _ = OtherColorDialog.run(red) }.map(\.count) == [1], "Color > Other…")
        #expect(closes(exists: false) { _ = OtherColorDialog.run(red) }.isEmpty)
    }
}

/// A dialog with no color well leaves the panel alone.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aDialogWithNoColorWellDoesNotTouchTheColorsPanel() {
    let settings = EditorSettings(defaults: testDefaults(#function))
    for d in [DefineSizesDialog(settings: settings), EditColorMenuDialog(settings: settings)] {
        d.show(on: nil)
        #expect(closes { d.pressOK() }.isEmpty)
    }
}
