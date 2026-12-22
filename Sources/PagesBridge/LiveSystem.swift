import Carbon.HIToolbox
import CoreGraphics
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
    /// Only read: what the mouse has done up to now.
    func mouse() -> MouseState
}

public extension SystemInput {
    func mouse() -> MouseState { MouseState() }
}

/// What the mouse has done. When it changes during a commit, the user can have moved the caret or
/// the selection in Pages, or Pages keeps our keys for later or throws them away.
public struct MouseState: Equatable, Sendable {
    /// All presses, releases and drags since the login.
    public var events: UInt32
    public var isDown: Bool

    public init(events: UInt32 = 0, isDown: Bool = false) {
        self.events = events
        self.isDown = isDown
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
    func startTap(_ handle: @escaping EventTap.Handler) -> (any EventTap)? { LiveTap.start(handle) }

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

    /// macOS counts the events of the session. It needs no permission and takes less than 0.1 ms.
    func mouse() -> MouseState {
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp,
                                    .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged]
        let events = types.reduce(UInt32(0)) {
            $0 &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: $1)
        }
        let isDown = [CGMouseButton.left, .right, .center].contains {
            CGEventSource.buttonState(.combinedSessionState, button: $0)
        }
        return MouseState(events: events, isDown: isDown)
    }
}

/// A session event tap on its own thread, so it answers at once even while the main thread waits
/// on AX (a slow tap is turned off by macOS and the keys get through). The thread keeps the tap,
/// and so its handler, until `stop`.
private final class LiveTap: EventTap, @unchecked Sendable {
    private let handle: Handler
    private let lock = NSLock()
    private var port: CFMachPort?
    private var runLoop: CFRunLoop?

    private init(_ handle: @escaping Handler) { self.handle = handle }

    static func start(_ handle: @escaping Handler) -> LiveTap? {
        let tap = LiveTap(handle)
        let ready = DispatchSemaphore(value: 0)
        Thread { tap.run(ready) }.start()
        ready.wait()
        return tap.lock.withLock { tap.port } == nil ? nil : tap
    }

    private func run(_ ready: DispatchSemaphore) {
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: CGEventMask(mask), callback: { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            return Unmanaged<LiveTap>.fromOpaque(info).takeUnretainedValue().handle(type, event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            ready.signal()
            return
        }
        CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        lock.withLock {
            port = t
            runLoop = CFRunLoopGetCurrent()
        }
        ready.signal()
        CFRunLoopRun()
    }

    func enable() { lock.withLock { if let port { CGEvent.tapEnable(tap: port, enable: true) } } }

    func stop() {
        let (t, rl) = lock.withLock { () -> (CFMachPort?, CFRunLoop?) in
            let r = (port, runLoop)
            port = nil
            runLoop = nil
            return r
        }
        if let t {
            CGEvent.tapEnable(tap: t, enable: false)
            CFMachPortInvalidate(t)
        }
        if let rl { CFRunLoopStop(rl) }
    }
}
