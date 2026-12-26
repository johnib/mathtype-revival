// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics

/// Measures how fast an open editor answers: from an input to the end of the main run loop's pass
/// that drew it, and each stretch that kept the main thread busy too long. Only times go to
/// `EditorUsage`, never the key, the item or the place.
///
/// A pass ends when the loop goes to sleep, and also when it exits with an event in the queue: Core
/// Animation commits the drawing at both. Without the exit, fast typing gave times of seconds.
@MainActor
final class EditorSpeed {
    /// The counters of the window's current open.
    var usage: EditorUsage?
    /// The equation still waits to be drawn: the input is not on the screen yet.
    var isDirty: () -> Bool = { false }
    /// The window can draw. Without it no time is taken: a covered window draws much later.
    var isVisible: () -> Bool = { true }

    /// A modal dialog is up. An input from before it, still not shown, is the one that opened it.
    var isModal: () -> Bool = { NSApp?.modalWindow != nil }

    /// The time of the click that the toolbar handles now. Not `NSApp.currentEvent`: that is an old
    /// event when VoiceOver presses a button.
    private(set) static var click: TimeInterval?
    static func clicked(_ event: NSEvent, _ handle: () -> Void) {
        click = event.timestamp
        defer { click = nil }
        handle()
    }

    private struct Pending { var input: EditorInput; let start, event: TimeInterval; let inModal: Bool }

    private let now: () -> TimeInterval
    private let phase: () -> FlowPhase
    private var pending: [Pending] = []
    private var passStart: TimeInterval?
    /// When the window got the keyboard first: no input starts before this (keys typed during the
    /// open come again with their old time).
    private var keyboardTime: TimeInterval?
    /// The first picture of the window is complete: before this the open is being measured, not the editor.
    private var isReady = false
    private var observer: CFRunLoopObserver?
    private var menuObserver: (any NSObjectProtocol)?

    /// `now`: the clock of `NSEvent.timestamp` (it stops while the Mac sleeps).
    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         phase: @escaping () -> FlowPhase = { Flow.activePhase }) {
        self.now = now
        self.phase = phase
    }

    func start() {
        guard observer == nil else { return }
        isReady = false
        keyboardTime = nil
        let activities: CFRunLoopActivity = [.beforeWaiting, .afterWaiting, .exit]
        // The last observer: Core Animation commits in one of its own, at the same two ends.
        let o = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, CFIndex.max) { [weak self] _, activity in
            MainActor.assumeIsolated {
                if activity == .afterWaiting { self?.passBegan() } else { self?.passEnded(waits: activity == .beforeWaiting) }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
        observer = o
        // Each command of a menu, also one that the window controller or the app does itself.
        menuObserver = NotificationCenter.default.addObserver(forName: NSMenu.willSendActionNotification, object: nil,
                                                              queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuCommand() }
        }
    }

    func stop() {
        if let observer { CFRunLoopObserverInvalidate(observer) }
        observer = nil
        if let menuObserver { NotificationCenter.default.removeObserver(menuObserver) }
        menuObserver = nil
        pending = []
        passStart = nil
    }

    /// The window has the keyboard now.
    func keyboardCame() { if keyboardTime == nil { keyboardTime = now() } }

    /// An input that the editor is about to handle. `event`: the time of its event, so that its wait
    /// for a busy main thread counts too; nil when there is no event of its own (VoiceOver, a menu).
    func began(_ input: EditorInput, event: TimeInterval? = nil) {
        let t = now()
        let raw = event.flatMap { $0 > 0 && $0 <= t ? $0 : nil }
        // One event can come here two times: a key equivalent and its key, a shortcut of a menu command.
        if let raw, pending.contains(where: { $0.event == raw }) { return }
        pending.append(Pending(input: input, start: max(raw ?? t, min(keyboardTime ?? 0, t)), event: raw ?? -1,
                               inModal: isModal()))
    }

    /// A menu command. A shortcut of it was measured as a key before it came here.
    func menuCommand() { if pending.isEmpty { began(.pick) } }

    /// A palette, a tab or a dialog opens. The key, menu command or pick that opened it waits for it.
    func panelOpens() {
        if pending.isEmpty { began(.panel, event: Self.click) } else { pending[pending.count - 1].input = .panel }
    }

    func passBegan() { passStart = now() }

    /// A pass of the run loop ended. `waits`: the loop sleeps next; else it goes on with the next event.
    func passEnded(waits: Bool) {
        let t = now()
        defer { passStart = waits ? nil : t }
        guard isVisible() else {
            // A new window can have the keyboard before macOS says that it is visible: its keys wait.
            if isReady { pending = [] }
            return
        }
        let drawn = !isDirty()
        if isModal() { for i in pending.indices where !pending[i].inModal { pending[i].input = .panel } }
        if isReady, let passStart {
            let cause: EditorWork = pending.last.map { EditorWork($0.input) }
                ?? (phase().rawValue.hasPrefix("commit") ? .commit : .other)
            usage?.busy(ms: (t - passStart) * 1_000, cause: cause)
        }
        guard drawn else { return }
        for p in pending { usage?.shown(p.input, ms: (t - p.start) * 1_000) }
        pending = []
        if !isReady, waits, let keyboardTime {
            isReady = true
            usage?.ready(ms: (t - keyboardTime) * 1_000)
        }
    }
}
