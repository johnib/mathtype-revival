// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
@testable import EditorUI

// #480: a hint of the host in the status bar, in place of the status text.

@MainActor
private func type(_ s: String, in c: EditorWindowController) {
    c.equationView.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aHintStaysWhileTheUserTypes() {
    let settings = EditorSettings(defaults: testDefaults("hint"))
    var w = settings.workspacePreferences
    w.allowTeXEntry = true
    settings.setWorkspacePreferences(w)
    let c = EditorWindowController(settings: settings)
    #expect(c.statusLabel.stringValue == c.statusText)
    c.hint = "Click in the text."
    #expect(c.statusLabel.stringValue == "Click in the text.")
    #expect(c.statusLabel.toolTip == "Click in the text.", "a narrow window cuts the text")
    type("x", in: c)
    #expect(c.statusLabel.stringValue == "Click in the text.")
    // What the user types as TeX shows nowhere else.
    type("\\", in: c)
    #expect(c.statusLabel.stringValue.contains("TeX: \\"))
    c.equationView.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    #expect(c.statusLabel.stringValue == "Click in the text.")
    c.hint = nil
    #expect(c.statusLabel.stringValue == c.statusText && c.statusLabel.toolTip == nil)
}

/// The user went to Pages, so the hint can be wrong. A dialog or an alert of the editor does not count.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theHintGoesAwayWhenTheUserLeavesTheEditor() async {
    let c = EditorWindowController(settings: EditorSettings(defaults: testDefaults("hintleave")))
    let left = Notification(name: NSWindow.didResignKeyNotification)
    var ours = true
    c.weHaveTheKeyboard = { ours }
    c.hint = "Click in the text."
    c.windowDidResignKey(left)
    await c.afterResign?.value
    #expect(c.hint == "Click in the text.")
    // The next window becomes key only after this one has resigned.
    c.windowDidResignKey(left)
    ours = false
    await c.afterResign?.value
    #expect(c.hint == nil)
    #expect(c.statusLabel.stringValue == c.statusText)
}
