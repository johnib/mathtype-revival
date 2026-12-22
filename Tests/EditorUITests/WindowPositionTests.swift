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

// #636: a new toolbar size makes the open editor wider. All of it stays on its screen, as a new editor there.

/// The visible frames of a screen of 1512 x 982 with the Dock at the bottom, one at its right, one at its left with the Dock
/// at the side, and one below.
private let screens = [NSRect(x: 0, y: 78, width: 1512, height: 871), NSRect(x: 1512, y: 0, width: 1920, height: 1055),
                       NSRect(x: -1640, y: 200, width: 1590, height: 875), NSRect(x: 0, y: -1080, width: 1920, height: 1055)]

@MainActor
private struct OpenEditor {
    let settings: EditorSettings, controller: EditorWindowController, isPanel: Bool
    var frame: NSRect { controller.window!.frame }

    init(_ name: String, panel: Bool = false) {
        settings = EditorSettings(defaults: testDefaults(name))
        isPanel = panel
        controller = EditorWindowController(settings: settings, keepsHostInFront: panel)
    }

    func move(right: CGFloat, top: CGFloat) {
        controller.window!.setFrameTopLeftPoint(NSPoint(x: right - frame.width, y: top))
        controller.windowDidMove(Notification(name: NSWindow.didMoveNotification))
    }

    func resize(width: CGFloat) {
        controller.window!.setFrame(NSRect(origin: frame.origin, size: NSSize(width: width, height: frame.height)), display: false)
    }

    func setToolbar(_ size: ToolbarSize) {
        var w = settings.workspacePreferences
        w.toolbarSize = size
        settings.setWorkspacePreferences(w)
    }

    /// A new editor with the settings of now.
    func next() -> NSRect {
        EditorWindowController(settings: EditorSettings(defaults: settings.defaults), keepsHostInFront: isPanel).window!.frame
    }
}

@MainActor
private func withScreens(_ frames: [NSRect], _ body: () throws -> Void) rethrows {
    let saved = EditorWindowController.visibleFrames
    defer { EditorWindowController.visibleFrames = saved }
    EditorWindowController.visibleFrames = { frames }
    try body()
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: [false, true]) func aLargeToolbarKeepsTheOpenEditorOnItsScreen(isPanel: Bool) {
    withScreens(screens) {
        for (i, screen) in screens.enumerated() {
            let e = OpenEditor("largeToolbar\(i)\(isPanel)", panel: isPanel)
            e.move(right: screen.maxX - 10, top: screen.maxY - 40)
            let small = e.frame
            for size in [ToolbarSize.large, .medium] {
                e.setToolbar(size)
                #expect(screen.contains(e.frame), "\(size) \(e.frame) on \(screen)")
                #expect(e.frame.width >= PaletteToolbarView.minimumWidth * size.scale && e.frame.maxY == small.maxY)
                let next = e.next()
                #expect(next.minX == e.frame.minX && next.maxY == e.frame.maxY && next.width == e.frame.width, "the next one opens there")
            }
            e.setToolbar(.small)
            #expect(e.frame.width == small.width && screen.contains(e.frame) && e.next().width == small.width)
            // At the bottom of the screen: it grows down, and moves up.
            e.move(right: screen.midX, top: screen.minY + e.frame.height)
            e.setToolbar(.large)
            #expect(screen.contains(e.frame), "\(e.frame) on \(screen)")
        }
    }
}

/// There is room at the right: it grows, and its top left corner stays.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aLargeToolbarMovesTheEditorOnlyWhenItMust() {
    withScreens(screens) {
        let e = OpenEditor("largeToolbarRoom")
        e.move(right: 100 + e.frame.width, top: 900)
        e.setToolbar(.large)
        #expect(e.frame.minX == 100 && e.frame.maxY == 900)
        // The user has put it over the edge: another part of the window that comes or goes does not move it.
        e.move(right: 1700, top: 900)
        let there = e.frame
        for _ in 0..<2 {
            e.controller.toggleRuler(nil)
            #expect(e.frame == there)
        }
    }
}

/// A screen that is narrower than the toolbar: as wide as the screen, also the next editor.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aLargeToolbarOnANarrowScreen() {
    let screen = NSRect(x: 0, y: 40, width: 800, height: 420)
    withScreens([screen]) {
        let e = OpenEditor("largeToolbarNarrow")
        #expect(screen.contains(e.frame), "\(e.frame)")
        e.setToolbar(.large)
        #expect(screen.contains(e.frame) && e.frame.width == 800, "\(e.frame)")
        let least = e.controller.window!.minSize
        #expect(least.width <= 800 && least.height <= 420, "\(least): a drag of its edge does not make it larger")
        #expect(e.next().size == e.frame.size)
    }
}

/// The width that the user gave the window comes back.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aWidthOfTheUserStays() {
    withScreens(screens) {
        let e = OpenEditor("largeToolbarOwnWidth")
        for width in [CGFloat(700), 1200] {
            e.move(right: 100 + e.frame.width, top: 900)
            e.resize(width: width)
            e.setToolbar(.large)
            #expect(abs(e.frame.width - max(width, PaletteToolbarView.minimumWidth * ToolbarSize.large.scale)) < 1)
            e.setToolbar(.small)
            #expect(e.frame.width == width)
        }
    }
}
