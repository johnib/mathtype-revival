// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
@testable import EditorUI

// #410: right after the Help window closed, the first click on the menu-bar icon did not
// open its menu: the app stayed active with no window until macOS handed the front to some
// app (once Ghostty, not Pages). Help now gives the front back at once to the app that was
// in front before it, when no window of ours is left.

@MainActor
private func otherApp() throws -> NSRunningApplication {
    try #require(NSWorkspace.shared.runningApplications.first { $0 != .current && $0.activationPolicy == .regular })
}

@MainActor
@Test(.noVisibleWindows) func closingHelpGivesTheFrontBackToTheAppBefore() throws {
    let help = GuideWindowController()
    let app = try otherApp()
    var given: [NSRunningApplication] = []
    help.giveFrontBack = { given.append($0) }
    help.otherWindowStays = { _ in false }
    help.returnApp = app
    help.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: help.window))
    #expect(given == [app])
    // Once only.
    help.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: help.window))
    #expect(given.count == 1)
}

/// With the editor still open, the front stays ours; and never "back" to ourselves.
@MainActor
@Test(.noVisibleWindows) func helpKeepsTheFrontWhileAnotherWindowOfOursStays() throws {
    let help = GuideWindowController()
    var given = 0
    help.giveFrontBack = { _ in given += 1 }
    help.otherWindowStays = { _ in true }
    help.returnApp = try otherApp()
    help.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: help.window))
    help.otherWindowStays = { _ in false }
    help.returnApp = .current
    help.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: help.window))
    #expect(given == 0)
}

/// The tracker keeps the last app other than ours that came to the front.
@MainActor
@Test(.noVisibleWindows) func theTrackerKeepsTheLastOtherApp() throws {
    let tracker = FrontAppTracker(center: NotificationCenter())
    let app = try otherApp()
    tracker.activated(app)
    tracker.activated(.current)
    #expect(tracker.lastOther == app)
}
