// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
@testable import EditorUI
import Testing

/// The steps to allow Pages (#665).
@MainActor
@Test(.noVisibleWindows) func theStepsFollowWhatTheUserDoes() {
    var access = PagesAccess.off
    var ready = 0
    let p = PagesPermissionPanel(appName: "App", pagesName: "Pages Creator Studio", access: { access }, done: { ready += 1 })
    let first = p.texts
    #expect(first.count > 1)
    access = .notForPages // the user chose another app
    p.look()
    #expect((p.texts != first) == PagesPermission.perApp, "macOS before 27.3 has one step")
    #expect(ready == 0)
    if PagesPermission.perApp { #expect(p.texts.contains { $0.contains("Pages Creator Studio") && $0.contains("Always") }) }
    access = .granted
    p.look()
    p.look()
    #expect(p.texts.count == 1 && p.texts[0].contains("Cmd+E"))
    #expect(ready == 1)
}

@MainActor
@Test(.noVisibleWindows) func anOlderMacOSHasOneStep() {
    #expect(PagesPermission.steps(appName: "App", pagesName: "Pages", access: .off, perApp: false).count == 1)
    #expect(PagesPermission.steps(appName: "App", pagesName: "Pages", access: .off, perApp: true).count == 5)
}

@MainActor
@Test(.noVisibleWindows) func theStepsGoBesideSystemSettings() throws {
    let main = try #require(NSScreen.screens.first).frame
    var settings: CGRect?
    let p = PagesPermissionPanel(appName: "App", pagesName: "Pages", access: { .off }, settingsWindow: { settings }, done: {})
    let before = p.panel.frame
    p.goBesideSettings()
    #expect(p.panel.frame == before, "System Settings is not there yet")
    settings = CGRect(x: 0, y: 150, width: 600, height: 400)
    p.goBesideSettings()
    #expect(p.panel.frame.minX == 612 && p.panel.frame.maxY == main.maxY - 150)
}
