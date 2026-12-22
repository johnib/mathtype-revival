// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
@testable import EditorUI

// #444: in Dark Mode the editor's dialogs stay light, as the editor window and the Define
// dialogs do. The Fence Alignment dialog and the "Load the default settings?" confirm were
// alerts that did not set the light look. App-level alerts (welcome, Report a Bug, launch and
// error alerts) follow the system look, as other macOS apps do.

@MainActor
@Test(.noVisibleWindows) func editorDialogsStayLightAndAppAlertsFollowTheSystemInDarkMode() {
    let app = NSApplication.shared
    let saved = app.appearance
    app.appearance = NSAppearance(named: .darkAqua)
    defer { app.appearance = saved }
    func look(_ w: NSWindow) -> NSAppearance.Name? { w.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) }
    // The editor's dialogs: light.
    #expect(look(AppAlert.editorDialog().window) == .aqua)
    #expect(look(FenceAlignmentDialog(current: nil, defaults: FenceDefaults()).alert.window) == .aqua)
    #expect(look(MatrixDialog(MatrixSpec(rows: 2, columns: 2)).alert.window) == .aqua)
    #expect(look(OtherColorDialog(start: nil).alert.window) == .aqua)
    // App-level alerts: the system look.
    let appAlert = AppAlert.make()
    #expect(appAlert.window.appearance == nil)
    #expect(look(appAlert.window) == .darkAqua)
}
