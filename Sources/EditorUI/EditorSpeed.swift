// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics

/// Measures how fast an open editor answers: from a key or a palette pick to the end of the main run
/// loop's pass that drew it, and each pass that kept the main thread busy too long. Only times go to
/// `EditorUsage`, never the key or the item.
@MainActor
final class EditorSpeed {
    enum Input { case key, pick }

    /// The counters of the window's current open.
    var usage: EditorUsage?
    /// The equation still waits to be drawn: the input is not on the screen yet.
    var isDirty: () -> Bool = { false }
    /// The window can draw. Without it no time is taken: a hidden window draws much later.
    var isVisible: () -> Bool = { true }

    private let now: () -> TimeInterval
    private var pending: [(input: Input, start: TimeInterval)] = []
    private var passStart: TimeInterval?
    /// No input starts before this: keys typed during the open come again with their old time.
    private var earliest: TimeInterval = 0
    private var observer: CFRunLoopObserver?

    /// `now`: the clock of `NSEvent.timestamp` (it stops while the Mac sleeps).
    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) { self.now = now }

    func start() {
        guard observer == nil else { return }
        let activities: CFRunLoopActivity = [.beforeTimers, .beforeWaiting, .afterWaiting]
        // The last observer: Core Animation draws in one of its own before the wait.
        let o = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, CFIndex.max) { [weak self] _, activity in
            MainActor.assumeIsolated {
                if activity == .afterWaiting { self?.passBegan() } else { self?.passEnded(waits: activity == .beforeWaiting) }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
        observer = o
    }

    func stop() {
        if let observer { CFRunLoopObserverInvalidate(observer) }
        observer = nil
        pending = []
        passStart = nil
    }

    /// The window has the keyboard now.
    func keyboardCame() { earliest = now() }

    /// An input that the editor is about to handle. `timestamp`: of its event, so the time that it
    /// waited for a busy main thread counts too.
    func began(_ input: Input, timestamp: TimeInterval?) {
        let t = now()
        var start = t
        if let timestamp, timestamp > 0, timestamp <= t { start = max(timestamp, min(earliest, t)) }
        // A key with Cmd can come two times: as a key equivalent and as a key.
        if let last = pending.last, last.input == input, last.start == start { return }
        pending.append((input, start))
    }

    func passBegan() { passStart = now() }

    /// A pass of the run loop ended. `waits`: the loop sleeps next; else it goes on at once.
    func passEnded(waits: Bool) {
        let t = now()
        if !isVisible() {
            pending = []
        } else {
            if let passStart { usage?.busy(ms: (t - passStart) * 1_000) }
            if waits, !pending.isEmpty, !isDirty() {
                for p in pending {
                    let ms = (t - p.start) * 1_000
                    switch p.input {
                    case .key: usage?.keyShown(ms: ms)
                    case .pick: usage?.pickShown(ms: ms)
                    }
                }
                pending = []
            }
        }
        passStart = waits ? nil : t
    }
}
