// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
@testable import EditorUI

/// #144: fast insert opens the editor as a non-activating panel, so Pages stays the active
/// app and the close causes no activation change (no 2.5 s Pages stall). The panel must take
/// the keyboard. The normal editor stays a regular window.
@MainActor
@Test(.noVisibleWindows) func fastInsertEditorIsANonActivatingPanelThatTakesTheKeyboard() throws {
    let fast = EditorWindowController(keepsHostInFront: true)
    let panel = try #require(fast.window as? EditorPanel)
    #expect(panel.styleMask.contains(.nonactivatingPanel))
    #expect(panel.styleMask.contains(.miniaturizable)) // Cmd+M (#646)
    #expect(panel.canBecomeKey)
    #expect(!panel.becomesKeyOnlyIfNeeded)
    #expect(!panel.hidesOnDeactivate)
    #expect(fast.keepsHostInFront)
    #expect(panel.initialFirstResponder === fast.equationView)

    let normal = EditorWindowController()
    #expect(!(normal.window is NSPanel))
    #expect(!normal.keepsHostInFront)
}

/// #646: macOS does not hide the app while Pages is in front, so with the panel Cmd+H does the same as Cmd+M.
@MainActor
@Test(.noVisibleWindows) func cmdHPutsTheFastInsertPanelAway() {
    final class Panel: EditorPanel {
        var minimizes = 0
        override func performMiniaturize(_ sender: Any?) { minimizes += 1 }
    }
    let panel = Panel(contentRect: .zero, styleMask: [.titled, .miniaturizable, .nonactivatingPanel], backing: .buffered, defer: true)
    #expect(panel.tryToPerform(#selector(NSApplication.hide(_:)), with: nil))
    #expect(panel.minimizes == 1)
}
