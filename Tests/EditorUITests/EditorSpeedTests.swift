// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
@testable import Diagnostics
@testable import EditorUI

// How fast an editor answers: from a key or a pick to the end of the pass that drew it.

@MainActor private final class Clock { var t: TimeInterval = 100 }

@Suite(.noVisibleWindows, .ownDefaults) struct EditorSpeedTests {}

extension EditorSpeedTests {

@MainActor private func measured() -> (EditorSpeed, Clock, EditorUsage) {
    let clock = Clock(), usage = EditorUsage()
    let speed = EditorSpeed(now: { clock.t })
    speed.usage = usage
    return (speed, clock, usage)
}

@MainActor @Test func aKeyCountsFromItsEventToTheEndOfThePass() {
    let (speed, clock, usage) = measured()
    speed.began(.key, timestamp: 99.970) // waited 30 ms for the main thread
    speed.began(.key, timestamp: 99.970) // the same event, as a key after a key equivalent
    clock.t = 100.020
    speed.passEnded(waits: true)
    let a = usage.closedAttributes(.commit)
    #expect(a[.editorKeyCount] == .int(1))
    #expect(a[.editorKeyP50Ms] == .int(50))
    #expect(a[.editorPickP50Ms] == nil)
}

@MainActor @Test func aKeyThatIsNotDrawnYetWaitsForTheNextPass() {
    let (speed, clock, usage) = measured()
    var dirty = true
    speed.isDirty = { dirty }
    speed.began(.key, timestamp: 100)
    clock.t = 100.010
    speed.passEnded(waits: true)
    #expect(usage.closedAttributes(.commit)[.editorKeyCount] == .int(0))
    dirty = false
    clock.t = 100.080
    speed.passEnded(waits: true)
    #expect(usage.closedAttributes(.commit)[.editorKeyMaxMs] == .int(80))
}

/// A key typed during the open comes again with its old time: the open has its own time.
@MainActor @Test func theTimeBeforeTheKeyboardCameDoesNotCount() {
    let (speed, clock, usage) = measured()
    speed.keyboardCame()
    speed.began(.key, timestamp: 90)
    clock.t = 100.005
    speed.passEnded(waits: true)
    #expect(usage.closedAttributes(.commit)[.editorKeyMaxMs] == .int(5))
}

@MainActor @Test func aHiddenWindowGivesNoTimes() {
    let (speed, clock, usage) = measured()
    speed.isVisible = { false }
    speed.passBegan()
    speed.began(.pick, timestamp: 100)
    clock.t = 105
    speed.passEnded(waits: true)
    let a = usage.closedAttributes(.commit)
    #expect(a[.editorPickMaxMs] == nil)
    #expect(a[.editorFreezeCount] == .int(0))
}

@MainActor @Test func onlyABusyPassOfMoreThan100MsIsAFreeze() {
    let (speed, clock, usage) = measured()
    func pass(_ s: Double, waits: Bool = true) { speed.passBegan(); clock.t += s; speed.passEnded(waits: waits) }
    pass(0.05)
    pass(0.15)
    pass(0.3)
    clock.t += 60 // the loop sleeps: not busy
    pass(0.01)
    let a = usage.closedAttributes(.commit)
    #expect(a[.editorFreezeCount] == .int(2))
    #expect(a[.editorFreezeMaxMs] == .int(300))
}

@Test func thePercentilesAreRealTimesOfTheWindow() {
    let times = (1...100).map(Double.init)
    #expect(EditorUsage.percentile(0.5, of: times) == 50)
    #expect(EditorUsage.percentile(0.95, of: times) == 95)
    #expect(EditorUsage.percentile(1, of: times) == 100)
    #expect(EditorUsage.percentile(0.95, of: [7]) == 7)
    #expect(EditorUsage.percentile(0.5, of: []) == nil)
}

/// The view and the toolbar really tell the window about keys and picks.
@MainActor @Test func aKeyAndAPickInAWindowAreMeasured() throws {
    let c = EditorWindowController(host: StandaloneHost(), settings: EditorSettings(defaults: testDefaults(#function)))
    c.showWindow(nil)
    defer { c.closeWithoutCommit() }
    c.speed.isDirty = { false }
    c.speed.isVisible = { true }
    let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.window?.windowNumber ?? 0, context: nil,
        characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7))
    c.equationView.keyDown(with: key)
    c.speed.passEnded(waits: true)
    try #require(c.paletteToolbar).barCells[0].pick()
    c.speed.passEnded(waits: true)
    let a = c.usage.closedAttributes(.standalone)
    #expect(a[.editorKeyCount] == .int(1))
    #expect(a[.editorPickP50Ms] != nil)
}

@Test func thePartsOfAnOpenAddUpToTheWholeOpen() {
    let flow = Flow.begin(.open)
    flow.setOpenParts(window: .milliseconds(300), shown: .milliseconds(420), total: .milliseconds(500))
    #expect(flow.currentAttributes[.openReadMs] == .int(300))
    #expect(flow.currentAttributes[.openWindowMs] == .int(120))
    #expect(flow.currentAttributes[.openKeyboardMs] == .int(80))
    // The keyboard came while the window was being shown.
    let quick = Flow.begin(.open)
    quick.setOpenParts(window: .milliseconds(10), shown: nil, total: .milliseconds(60))
    #expect(quick.currentAttributes[.openWindowMs] == .int(50))
    #expect(quick.currentAttributes[.openKeyboardMs] == .int(0))
}

}
