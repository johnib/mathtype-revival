import AppKit
import Testing
import MathCore
@testable import EditorUI

// #444: in Dark Mode the editor's dialogs stay light, as the editor window and the Define
// dialogs do. The Fence Alignment dialog and the "Load the default settings?" confirm are
// alerts made by AppAlert.make, which did not set the light look.

@MainActor
@Test(.noVisibleWindows) func appAlertsStayLightInDarkMode() {
    let app = NSApplication.shared
    let saved = app.appearance
    app.appearance = NSAppearance(named: .darkAqua)
    defer { app.appearance = saved }
    let alert = AppAlert.make()
    #expect(alert.window.appearance?.name == .aqua)
    #expect(alert.window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua)
    let fence = FenceAlignmentDialog(current: nil, defaults: FenceDefaults())
    #expect(fence.alert.window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua)
}
