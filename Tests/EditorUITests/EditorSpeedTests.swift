// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
@testable import Diagnostics
@testable import EditorUI

// How fast an editor answers: from a key or a pick to the end of the pass that drew it.

@MainActor private final class Clock { var t: TimeInterval = 100 }

@Suite(.noVisibleWindows, .ownDefaults) struct EditorSpeedTests {}

extension EditorSpeedTests {

/// A window that had the keyboard at 50 and whose first picture is complete.
@MainActor private func measured(phase: FlowPhase = .idle) -> (EditorSpeed, Clock, EditorUsage) {
    let clock = Clock(), usage = EditorUsage()
    let speed = EditorSpeed(now: { clock.t }, phase: { phase })
    speed.usage = usage
    clock.t = 50
    speed.keyboardCame()
    speed.passEnded(waits: true)
    clock.t = 100
    return (speed, clock, usage)
}

@MainActor @Test func aKeyCountsFromItsEventToTheEndOfThePass() {
    let (speed, clock, usage) = measured()
    speed.began(.key, event: 99.970) // waited 30 ms for the main thread
    speed.began(.key, event: 99.970) // the same event, as a key after a key equivalent
    speed.menuCommand() // the shortcut of a menu command
    clock.t = 100.030
    speed.passEnded(waits: true)
    let a = usage.closedAttributes(.commit)
    #expect(a[.editorKeyCount] == .int(1))
    #expect(a[.editorKeySlowCount] == .int(1))
    #expect(a[.editorKeyP50Ms] == .int(60))
    #expect(a[.editorKeyFirstMs] == .int(60))
    #expect(a[.editorPickCount] == .int(0))
    #expect(a[.editorPickP50Ms] == nil)
}

/// Fast typing: the loop does not sleep between the keys, but each one is drawn.
@MainActor @Test func aKeyIsShownAlsoWhenTheLoopGoesOnWithTheNextOne() {
    let (speed, clock, usage) = measured()
    for i in 0..<10 {
        clock.t = 100 + Double(i) * 0.03
        speed.began(.key, event: clock.t)
        clock.t = 100.02 + Double(i) * 0.03
        speed.passEnded(waits: false)
    }
    #expect(usage.closedAttributes(.commit)[.editorKeyMaxMs] == .int(20))
    #expect(usage.closedAttributes(.commit)[.editorKeyCount] == .int(10))
}

@MainActor @Test func aKeyThatIsNotDrawnYetWaitsForTheNextPass() {
    let (speed, clock, usage) = measured()
    var dirty = true
    speed.isDirty = { dirty }
    speed.began(.key, event: 100)
    clock.t = 100.010
    speed.passEnded(waits: true)
    #expect(usage.closedAttributes(.commit)[.editorKeyCount] == .int(0))
    dirty = false
    clock.t = 100.080
    speed.passEnded(waits: true)
    #expect(usage.closedAttributes(.commit)[.editorKeyMaxMs] == .int(80))
}

/// Keys typed during the open come again with their old times: the open has its own time, and each key counts.
@MainActor @Test func theTimeBeforeTheKeyboardCameDoesNotCount() {
    let (speed, clock, usage) = measured()
    speed.began(.key, event: 40)
    speed.began(.key, event: 41)
    clock.t = 50.005 // directly after the keyboard came
    speed.passEnded(waits: true)
    let a = usage.closedAttributes(.commit)
    #expect(a[.editorKeyMaxMs] == .int(5))
    #expect(a[.editorKeyCount] == .int(2))
}

@MainActor @Test func aCoveredWindowGivesNoTimes() {
    let (speed, clock, usage) = measured()
    speed.isVisible = { false }
    speed.passBegan()
    speed.began(.pick)
    clock.t = 105
    speed.passEnded(waits: true)
    let a = usage.closedAttributes(.commit)
    #expect(a[.editorPickMaxMs] == nil)
    #expect(a[.editorFreezeCount] == .int(0))
}

@MainActor @Test func aBusyMainThreadIsASlowPassOrAFreezeWithItsCause() {
    let (speed, clock, usage) = measured(phase: FlowPhase(.commit, .paste))
    func pass(_ s: Double, _ input: EditorInput? = nil) {
        speed.passBegan()
        if let input { speed.began(input) }
        clock.t += s
        speed.passEnded(waits: true)
        clock.t += 60 // the loop sleeps: not busy
    }
    pass(0.02)
    pass(0.05)
    #expect(usage.closedAttributes(.commit)[.editorFreezeCause] == nil)
    pass(0.15)
    #expect(usage.closedAttributes(.commit)[.editorFreezeCause] == .token(EditorWork.commit))
    pass(0.3, .pointer)
    let a = usage.closedAttributes(.commit)
    #expect(a[.editorSlowPassCount] == .int(1))
    #expect(a[.editorFreezeCount] == .int(2))
    #expect(a[.editorFreezeMaxMs] == .int(300))
    #expect(a[.editorFreezeCause] == .token(EditorWork.pointer))
}

@MainActor @Test func theFirstPictureHasItsOwnTimeAndIsNoFreeze() {
    let clock = Clock(), usage = EditorUsage(), speed = EditorSpeed(now: { clock.t })
    speed.usage = usage
    speed.passBegan()
    speed.keyboardCame()
    clock.t += 0.4
    speed.passEnded(waits: true)
    let a = usage.closedAttributes(.commit)
    #expect(a[.editorReadyMs] == .int(400))
    #expect(a[.editorFreezeCount] == .int(0))
}

/// The key that opens a dialog waits for the dialog, not for the equation.
@MainActor @Test func theInputThatOpensAPanelIsMeasuredAsAPanel() {
    let (speed, clock, usage) = measured()
    speed.began(.key, event: 100)
    speed.panelOpens()
    clock.t = 100.07
    speed.passEnded(waits: true)
    let a = usage.closedAttributes(.commit)
    #expect(a[.editorPanelMaxMs] == .int(70))
    #expect(a[.editorKeyCount] == .int(0))
}

@Test func thePercentilesAreRealTimesOfTheWindow() {
    let times = (1...100).map(Double.init)
    #expect(EditorUsage.percentile(0.5, of: times) == 50)
    #expect(EditorUsage.percentile(0.95, of: times) == 95)
    #expect(EditorUsage.percentile(0.95, of: [7]) == 7)
    #expect(EditorUsage.percentile(0.5, of: []) == nil)
}

@Test func theSlowestTimeIsKeptInALongSession() {
    let usage = EditorUsage()
    for _ in 0..<5_000 { usage.shown(.key, ms: 5) }
    usage.shown(.key, ms: 900)
    let a = usage.closedAttributes(.commit)
    #expect(a[.editorKeyMaxMs] == .int(900))
    #expect(a[.editorKeyCount] == .int(1_000))
    #expect(a[.editorKeySlowCount] == .int(0), "the slow ones are a part of the counted ones")
}

/// Keys typed again at the open: the window can have the keyboard before macOS says that it is visible.
@MainActor @Test func theFirstKeysWaitUntilTheWindowIsVisible() {
    let clock = Clock(), usage = EditorUsage(), speed = EditorSpeed(now: { clock.t })
    var visible = false
    speed.usage = usage
    speed.isVisible = { visible }
    speed.keyboardCame()
    speed.began(.key, event: 99)
    clock.t += 0.02
    speed.passEnded(waits: true)
    visible = true
    clock.t += 0.02
    speed.passEnded(waits: true)
    #expect(usage.closedAttributes(.commit)[.editorKeyFirstMs] == .int(40))
}

/// The matrix and color dialogs run modally inside the key or the menu command that opens them.
@MainActor @Test func anInputThatRunsAModalDialogIsAPanel() {
    let (speed, clock, usage) = measured()
    var modal = false
    speed.isModal = { modal }
    speed.began(.key, event: 100)
    modal = true
    clock.t = 100.09
    speed.passEnded(waits: true)
    speed.began(.key) // in the dialog
    speed.passEnded(waits: true)
    let a = usage.closedAttributes(.commit)
    #expect(a[.editorPanelMaxMs] == .int(90))
    #expect(a[.editorKeyCount] == .int(1))
}

/// A command that the window controller does itself (zoom) is measured too, a pick waits from its click.
@MainActor @Test func aMenuCommandAndAClickInTheToolbarAreMeasured() throws {
    let c = EditorWindowController(host: StandaloneHost(), settings: EditorSettings(defaults: testDefaults(#function)))
    c.showWindow(nil)
    defer { c.closeWithoutCommit() }
    c.speed.isDirty = { false }
    c.speed.isVisible = { true }
    NotificationCenter.default.post(name: NSMenu.willSendActionNotification, object: NSMenu())
    c.speed.passEnded(waits: true)
    #expect(c.usage.closedAttributes(.standalone)[.editorPickCount] == .int(1))
    c.speed.keyboardCame()
    let cell = try #require(c.paletteToolbar).barCells[0]
    let at = cell.convert(NSPoint(x: cell.bounds.midX, y: cell.bounds.midY), to: nil)
    // The click waited for a busy main thread.
    Thread.sleep(forTimeInterval: 0.08)
    let click = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: at, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime - 0.06, windowNumber: c.window?.windowNumber ?? 0, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 0))
    cell.mouseUp(with: click)
    c.speed.passEnded(waits: true)
    #expect(c.usage.closedAttributes(.standalone)[.editorPickSlowCount] == .int(1))
    #expect(EditorSpeed.click == nil)
}

@Test func eachInputHasAllItsAttributes() {
    for input in EditorInput.allCases {
        for stat in ["count", "slow_count", "p50_ms", "p95_ms", "max_ms"] {
            #expect(TelemetryAttribute(rawValue: "mtr.editor.\(input.rawValue)_\(stat)") != nil, "\(input) \(stat)")
        }
    }
}

/// The view and the toolbar really tell the window about each kind of input, and about the work.
@MainActor @Test func theInputsOfARealWindowAreMeasured() throws {
    let c = EditorWindowController(host: StandaloneHost(), settings: EditorSettings(defaults: testDefaults(#function)))
    c.showWindow(nil)
    defer { c.closeWithoutCommit() }
    c.speed.isDirty = { false }
    c.speed.isVisible = { true }
    let now = ProcessInfo.processInfo.systemUptime, number = c.window?.windowNumber ?? 0
    let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: now,
        windowNumber: number, context: nil, characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7))
    c.equationView.keyDown(with: key)
    #expect(c.equationView.waitsForDraw)
    c.speed.passEnded(waits: true)
    try #require(c.paletteToolbar).barCells[0].pick()
    c.speed.passEnded(waits: true)
    let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: now,
        windowNumber: number, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    c.equationView.mouseDown(with: click)
    c.speed.passEnded(waits: true)
    try #require(c.paletteToolbar).selectTab(1)
    c.speed.passEnded(waits: true)
    let a = c.usage.closedAttributes(.standalone)
    for count in [TelemetryAttribute.editorKeyCount, .editorPickCount, .editorPointerCount, .editorPanelCount] {
        #expect(a[count] == .int(1), "\(count)")
    }
    #expect(a[.editorLayoutMaxMs] != nil)
}

/// The drawing clears the mark, and a blink of the insertion point does not set it.
@MainActor @Test func theViewKnowsIfAChangeWaitsForItsDrawing() throws {
    let view = EquationView(frame: NSRect(x: 0, y: 0, width: 200, height: 80))
    view.wantsLayer = true
    var draws = 0
    view.onWork = { stage, _ in if stage == .draw { draws += 1 } }
    view.needsDisplay = true
    #expect(view.waitsForDraw)
    let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    #expect(!view.waitsForDraw)
    view.setNeedsDisplay(NSRect(x: 0, y: 0, width: 2, height: 9))
    #expect(!view.waitsForDraw)
    view.cacheDisplay(in: view.bounds, to: rep)
    #expect(draws == 1)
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
