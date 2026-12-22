// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
@testable import EditorUI

// #430: the editor opens where the last one was, if that place is on a screen now; else
// centered. Only the top-left corner is kept: the size follows the toolbar.

@MainActor
private func editor(_ defaults: UserDefaults) -> EditorWindowController {
    EditorWindowController(settings: EditorSettings(defaults: defaults))
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theEditorOpensWhereTheLastOneWas() throws {
    let saved = EditorWindowController.visibleFrames
    defer { EditorWindowController.visibleFrames = saved }
    EditorWindowController.visibleFrames = { [NSRect(x: 0, y: 0, width: 1500, height: 950)] }
    let defaults = testDefaults("windowPosition")
    let first = editor(defaults)
    let centered = try #require(first.window?.frame)
    first.window?.setFrameTopLeftPoint(NSPoint(x: 120, y: 800))
    first.windowDidMove(Notification(name: NSWindow.didMoveNotification))
    let second = editor(defaults)
    let frame = try #require(second.window?.frame)
    #expect(frame.minX == 120 && frame.maxY == 800, "\(frame)")
    #expect(frame.size == centered.size)
}

/// The display changed: the old place is off every screen, so the editor opens centered.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func anOffScreenPlaceIsNotUsed() throws {
    let saved = EditorWindowController.visibleFrames
    defer { EditorWindowController.visibleFrames = saved }
    EditorWindowController.visibleFrames = { [NSRect(x: 0, y: 0, width: 1500, height: 950)] }
    let defaults = testDefaults("windowPositionOff")
    defaults.set(NSStringFromPoint(NSPoint(x: 3000, y: 800)), forKey: EditorWindowController.positionKey)
    let plain = try #require(editor(testDefaults("windowPositionNone")).window?.frame)
    let frame = try #require(editor(defaults).window?.frame)
    #expect(frame == plain, "centered, as with no saved place")
}

/// Opening does not overwrite the kept place with the centered one.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func openingKeepsTheSavedPlace() throws {
    let saved = EditorWindowController.visibleFrames
    defer { EditorWindowController.visibleFrames = saved }
    EditorWindowController.visibleFrames = { [NSRect(x: 0, y: 0, width: 1500, height: 950)] }
    let defaults = testDefaults("windowPositionKeep")
    let place = NSStringFromPoint(NSPoint(x: 200, y: 700))
    defaults.set(place, forKey: EditorWindowController.positionKey)
    _ = editor(defaults)
    #expect(defaults.string(forKey: EditorWindowController.positionKey) == place)
}
