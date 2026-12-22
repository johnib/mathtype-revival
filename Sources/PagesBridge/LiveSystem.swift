// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Diagnostics
import EditorUI
import Foundation

/// What acts on the keyboard of the whole Mac, not of this app alone: the event tap that holds
/// the user's keys, the keys we post, and the Cmd+E hot key.
public protocol SystemInput: Sendable {
    /// Starts an event tap for the key events of the session. `handle` gets each one on the tap's
    /// own thread; nil drops it. Returns nil when macOS gives no tap.
    func startTap(_ handle: @escaping EventTap.Handler) -> (any EventTap)?
    /// To the app `pid` only, or with nil to the app in front.
    func post(_ event: CGEvent, to pid: pid_t?)
    /// Returns what takes the hot key off again. Throws the Carbon status on failure.
    @MainActor
    func registerHotKey(_ keyCode: UInt32, modifiers: UInt32, id: UInt32) throws -> @MainActor () -> Void
    /// Only read: what the mouse has done up to now. The presses count only from `watchMouse` on.
    func mouse() -> MouseState
    /// Counts the mouse presses until `stop`. nil when macOS gives no tap: then `mouse` goes by the
    /// button state at each look, and a click between two looks is not seen.
    func watchMouse() -> (any MouseWatch)?
}

public extension SystemInput {
    func mouse() -> MouseState { MouseState() }
    func watchMouse() -> (any MouseWatch)? { nil }
}

public protocol MouseWatch: AnyObject, Sendable {
    func stop()
}

/// What the mouse has done. When there is a press during a commit, the user can have moved the caret or
/// the selection in Pages, or Pages keeps our keys for later or throws them away.
public struct MouseState: Equatable, Sendable {
    /// The presses that the app has seen, without those in our own windows: they do not reach Pages.
    public var presses: UInt32
    public var isDown: Bool

    public init(presses: UInt32 = 0, isDown: Bool = false) {
        self.presses = presses
        self.isDown = isDown
    }
}

/// The mouse presses that can reach Pages, from an event tap that only listens (it gets a press in 0 to
/// 4 ms, and the press does not wait for it).
///
/// Do not use the event counters of macOS for this (`CGEventSource.counterForEventType`, and
/// `secondsSinceLastEventType`), in any state: they are up to 0.5 s late (measured). The click that
/// started a commit counted as a new one and stopped it, and a real click in Pages was seen after more
/// keys had gone out. The button state is live.
final class MousePresses: @unchecked Sendable {
    struct Window {
        var pid: pid_t
        var frame: CGRect
    }

    private let lock = NSLock()
    private var count: UInt32 = 0
    /// The taps that work.
    private var taps: Set<Int> = []
    private var lastTap = 0
    private var wasDown = false

    func tapStarted() -> Int {
        lock.withLock {
            lastTap += 1
            taps.insert(lastTap)
            return lastTap
        }
    }

    /// Stopped, or macOS turned it off.
    func tapEnded(_ tap: Int) { lock.withLock { _ = taps.remove(tap) } }

    /// The tap got a press. One from before `start` of its commit is not new: it can be the click that
    /// started it. `windows`: those on the screen, the front one first.
    func press(at point: CGPoint, time: CGEventTimestamp, start: CGEventTimestamp, windows: [Window], me: pid_t, pages: Set<pid_t>) {
        if time > 0, time < start { return }
        if !Self.isInOurWindow(point, windows: windows, me: me, pages: pages) { lock.withLock { count &+= 1 } }
    }

    /// The presses up to now. With no tap that works, a button that is down is one: it can be in Pages.
    func seen(isDown: Bool) -> UInt32 {
        lock.withLock {
            if taps.isEmpty, isDown, !wasDown { count &+= 1 }
            wasDown = isDown
            return count
        }
    }

    /// The press goes to a window of ours, not to Pages below it. The windows of other apps do not
    /// count: the Dock and the Notification Center have clear ones over the whole screen, and a real one
    /// gets the press and the front, which stops the commit too.
    static func isInOurWindow(_ point: CGPoint, windows: [Window], me: pid_t, pages: Set<pid_t>) -> Bool {
        windows.first { $0.frame.contains(point) && ($0.pid == me || pages.contains($0.pid)) }?.pid == me
    }

    /// The windows on the screen, the front one first (under 1 ms). Owners and frames only.
    static func windowsOnScreen() -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: b) else { return nil }
            return Window(pid: pid, frame: frame)
        }
    }
}

public protocol EventTap: AnyObject, Sendable {
    typealias Handler = @Sendable (CGEventType, CGEvent) -> Unmanaged<CGEvent>?
    /// On again, after macOS turned it off.
    func enable()
    func stop()
}

/// The switch between the real keyboard and clipboard and none.
///
/// It is off until the app turns it on at launch, and nothing else may (`RealSystemSafetyTests`):
/// a test run with a real tap held, dropped and typed again what a person typed on that Mac. Off
/// is the default, so a new test is safe with no setup of its own.
public enum LiveSystem {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var live: (any SystemInput)?
    /// For a test: its own fake.
    @TaskLocal static var testInput: (any SystemInput)?

    static var input: any SystemInput { testInput ?? lock.withLock { live } ?? NoInput() }

    /// The app calls this once, before it makes anything that uses the keyboard or the clipboard.
    @MainActor
    public static func turnOn() {
        lock.withLock { live = LiveInput() }
        UserClipboard.useGeneral()
        KeyLayout.followTheMac()
        ClipboardLoan.liveFetch = ClipboardFetch.start
        OtherDevice.live = ClipboardLoan.forThePaste
        // The first look at the window list of a process takes 40 ms, too long for the first press.
        DispatchQueue.global(qos: .utility).async { _ = MousePresses.windowsOnScreen() }
    }
}

/// Off: a tap that gets no events, posts that go nowhere, a hot key that never fires.
private struct NoInput: SystemInput {
    private final class Tap: EventTap {
        func enable() {}
        func stop() {}
    }
    func startTap(_ handle: @escaping EventTap.Handler) -> (any EventTap)? { Tap() }
    func post(_ event: CGEvent, to pid: pid_t?) {}
    func registerHotKey(_ keyCode: UInt32, modifiers: UInt32, id: UInt32) throws -> @MainActor () -> Void { {} }
}

private struct LiveInput: SystemInput {
    func startTap(_ handle: @escaping EventTap.Handler) -> (any EventTap)? {
        LiveTap.start([.keyDown, .keyUp, .flagsChanged], .defaultTap, handle)
    }

    func post(_ event: CGEvent, to pid: pid_t?) {
        if let pid { event.postToPid(pid) } else { event.post(tap: .cghidEventTap) }
    }

    func registerHotKey(_ keyCode: UInt32, modifiers: UInt32, id: UInt32) throws -> @MainActor () -> Void {
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: HotKeyCenter.signature, id: id)
        let status = RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { throw PagesBridgeError.hotKeyRegistration(status) }
        return { UnregisterEventHotKey(ref) }
    }

    func mouse() -> MouseState {
        let isDown = [CGMouseButton.left, .right, .center].contains {
            CGEventSource.buttonState(.combinedSessionState, button: $0)
        }
        return MouseState(presses: Self.presses.seen(isDown: isDown), isDown: isDown)
    }

    private static let presses = MousePresses()

    func watchMouse() -> (any MouseWatch)? {
        let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) // the clock of the event timestamps
        let presses = Self.presses, id = presses.tapStarted()
        let tap = LiveTap.start([.leftMouseDown, .rightMouseDown, .otherMouseDown], .listenOnly) { type, event in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                presses.tapEnded(id)
                DispatchQueue.main.async { Diag.log(.commit, .error, "macOS turned the mouse tap off: only the button state now") }
            } else {
                let pages = NSRunningApplication.runningApplications(withBundleIdentifier: Pages.bundleID)
                presses.press(at: event.location, time: event.timestamp, start: start, windows: MousePresses.windowsOnScreen(),
                              me: getpid(), pages: Set(pages.map(\.processIdentifier)))
            }
            return Unmanaged.passUnretained(event)
        }
        guard let tap else {
            presses.tapEnded(id)
            return nil
        }
        return Watch(tap: tap) { presses.tapEnded(id) }
    }

    private final class Watch: MouseWatch {
        let tap: LiveTap
        let ended: @Sendable () -> Void
        init(tap: LiveTap, ended: @escaping @Sendable () -> Void) {
            self.tap = tap
            self.ended = ended
        }
        func stop() {
            ended()
            tap.stop()
        }
    }
}

/// A session event tap on its own thread, so it answers at once even while the main thread waits
/// on AX (a slow tap is turned off by macOS and the keys get through).
private final class LiveTap: EventTap, @unchecked Sendable {
    private let handle: Handler
    private let lock = NSLock()
    private var thread: PortThread?

    private init(_ handle: @escaping Handler) { self.handle = handle }

    static func start(_ types: [CGEventType], _ options: CGEventTapOptions, _ handle: @escaping Handler) -> LiveTap? {
        let tap = LiveTap(handle)
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        // The thread has `tap` until it ends: the callback does not keep it.
        guard let thread = PortThread({
            let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: options,
                                         eventsOfInterest: mask, callback: { _, type, event, info in
                guard let info else { return Unmanaged.passUnretained(event) }
                return Unmanaged<LiveTap>.fromOpaque(info).takeUnretainedValue().got(type, event)
            }, userInfo: Unmanaged.passUnretained(tap).toOpaque())
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return port
        }) else { return nil }
        tap.lock.withLock { tap.thread = thread }
        return tap
    }

    private func got(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS says too that `stop` turned the tap off.
        if type == .tapDisabledByUserInput, lock.withLock({ thread == nil }) { return Unmanaged.passUnretained(event) }
        return handle(type, event)
    }

    func enable() { lock.withLock { thread?.port }.map { CGEvent.tapEnable(tap: $0, enable: true) } }

    /// The events that macOS has sent to the tap before still go to the handler: when the port was closed
    /// at once, they were lost (measured with events 1 ms apart: in 61 of 240 stops; now in none).
    func stop() {
        let thread = lock.withLock { () -> PortThread? in
            defer { self.thread = nil }
            return self.thread
        }
        guard let thread else { return }
        CGEvent.tapEnable(tap: thread.port, enable: false)
        thread.stop()
    }
}

/// A thread that works on what comes to a port, one after the other, until `stop`.
final class PortThread: @unchecked Sendable {
    let port: CFMachPort
    private let runLoop: CFRunLoop

    /// `makePort` runs on the thread, which keeps what it has captured until it ends. nil: no port.
    init?(_ makePort: @escaping @Sendable () -> CFMachPort?) {
        final class Started: @unchecked Sendable { var it: (port: CFMachPort, runLoop: CFRunLoop)? }
        let started = Started()
        let ready = DispatchSemaphore(value: 0)
        Thread {
            withExtendedLifetime(makePort) {
                guard let port = makePort(), let runLoop = CFRunLoopGetCurrent() else {
                    ready.signal()
                    return
                }
                CFRunLoopAddSource(runLoop, CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
                started.it = (port, runLoop)
                ready.signal()
                CFRunLoopRun()
                // Stopped: first what waits in the port, until nothing comes for a while.
                while CFRunLoopRunInMode(.defaultMode, 0.1, true) == .handledSource {}
                CFMachPortInvalidate(port)
            }
        }.start()
        ready.wait()
        guard let it = started.it else { return nil }
        (port, runLoop) = it
    }

    /// The port must get nothing new from here on. Does not wait for the thread.
    func stop() {
        // Not `CFRunLoopStop` itself: that does nothing when the thread is not in the loop yet.
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { CFRunLoopStop(CFRunLoopGetCurrent()) }
        CFRunLoopWakeUp(runLoop)
    }
}
