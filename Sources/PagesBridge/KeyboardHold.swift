import CoreGraphics
import Foundation

/// Holds back the user's keys while a commit types into Pages (#96).
///
/// A commit takes about 2 s (paste, Backspace, Shift+Left, Baseline Shift through AX, Right,
/// Baseline Shift 0 at the caret). Keys the user typed in that time went in between our keys:
/// the text took the picture's Baseline Shift (too low), or was lost. While held, a session
/// event tap keeps every key press that is not ours; `release` types them again, in order,
/// after the commit, at the caret right after the picture.
@MainActor
public protocol KeyboardHolding {
    func hold()
    func release()
}

/// Marks our own key events (KeySender), so the hold lets them through.
public enum OwnEvents {
    public static let userData: Int64 = 0x4D54_5256 // "MTRV"

    public static func isOurs(_ e: CGEvent) -> Bool { e.getIntegerValueField(.eventSourceUserData) == userData }
}

/// A key the user pressed while the keyboard was held.
public struct HeldKey: Equatable, Sendable {
    /// The characters it typed; nil for keys that type none (arrows, Delete, Return) and for
    /// shortcuts (Cmd or Control), which go in again as the same key and modifiers.
    public var text: String?
    public var keyCode: CGKeyCode
    public var flags: UInt64

    public init(text: String?, keyCode: CGKeyCode, flags: UInt64) {
        self.text = text
        self.keyCode = keyCode
        self.flags = flags
    }

    /// From a key-down event, as it was typed (the characters are read when it comes in).
    public init(_ e: CGEvent) {
        var n = 0
        var chars = [UniChar](repeating: 0, count: 16)
        e.keyboardGetUnicodeString(maxStringLength: chars.count, actualStringLength: &n, unicodeString: &chars)
        let s = String(utf16CodeUnits: chars, count: n)
        let shortcut = !e.flags.intersection([.maskCommand, .maskControl]).isEmpty
        let printable = !s.isEmpty && s.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F && !(0xF700...0xF8FF).contains($0.value) }
        self.init(text: shortcut || !printable ? nil : s,
                  keyCode: CGKeyCode(e.getIntegerValueField(.keyboardEventKeycode)), flags: e.flags.rawValue)
    }
}

/// What the tap does with one event: ours and everything that is not a key pass; the
/// user's key presses are kept; their key-ups and modifier changes are dropped.
enum HoldDecision: Equatable { case pass, keep, drop }

func holdDecision(type: CGEventType, ours: Bool) -> HoldDecision {
    if ours { return .pass }
    switch type {
    case .keyDown: return .keep
    case .keyUp, .flagsChanged: return .drop
    default: return .pass
    }
}

/// The real hold: a session event tap on its own thread, so it answers at once even while
/// the main thread waits on AX (a slow tap is turned off by macOS and the keys get through).
public final class KeyboardHold: @unchecked Sendable {
    private let lock = NSLock()
    private var keptKeys: [HeldKey] = []
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    /// Types the held keys again (tests replace it).
    public var replay: @MainActor ([HeldKey]) -> Void = { KeyboardHold.type($0) }
    public private(set) var timeouts = 0

    public init() {}

    public var kept: [HeldKey] { lock.withLock { keptKeys } }

    @MainActor
    public func hold() {
        guard tap == nil else { return }
        lock.withLock { keptKeys = [] }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
                | (1 << CGEventType.flagsChanged.rawValue)
            let me = Unmanaged.passUnretained(self).toOpaque()
            if let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                         eventsOfInterest: CGEventMask(mask), callback: { _, type, event, info in
                guard let info else { return Unmanaged.passUnretained(event) }
                return Unmanaged<KeyboardHold>.fromOpaque(info).takeUnretainedValue().handle(type, event)
            }, userInfo: me) {
                let source = CFMachPortCreateRunLoopSource(nil, t, 0)
                CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
                CGEvent.tapEnable(tap: t, enable: true)
                self.lock.withLock {
                    self.tap = t
                    self.runLoop = CFRunLoopGetCurrent()
                }
                ready.signal()
                CFRunLoopRun()
            } else {
                ready.signal()
            }
        }
        thread.start()
        ready.wait()
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.withLock {
                timeouts += 1
                if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            }
            return Unmanaged.passUnretained(event)
        }
        switch holdDecision(type: type, ours: OwnEvents.isOurs(event)) {
        case .pass: return Unmanaged.passUnretained(event)
        case .drop: return nil
        case .keep:
            let key = HeldKey(event)
            lock.withLock { keptKeys.append(key) }
            return nil
        }
    }

    @MainActor
    public func release() {
        let (t, rl, keys) = lock.withLock { () -> (CFMachPort?, CFRunLoop?, [HeldKey]) in
            let r = (tap, runLoop, keptKeys)
            tap = nil
            runLoop = nil
            keptKeys = []
            return r
        }
        if let t {
            CGEvent.tapEnable(tap: t, enable: false)
            CFMachPortInvalidate(t)
        }
        if let rl { CFRunLoopStop(rl) }
        if !keys.isEmpty { replay(keys) }
    }

    /// Text as Unicode strings with no modifiers (exact characters, whatever the modifier
    /// state is now); other keys as the same key and modifiers. A short gap between keys.
    @MainActor
    public static func type(_ keys: [HeldKey]) {
        let src = CGEventSource(stateID: .privateState)
        for k in keys {
            let code: CGKeyCode = k.text == nil ? k.keyCode : 0
            guard let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true),
                  let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false) else { continue }
            if let text = k.text {
                let u = Array(text.utf16)
                down.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
                up.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
                down.flags = []
                up.flags = []
            } else {
                down.flags = CGEventFlags(rawValue: k.flags)
                up.flags = CGEventFlags(rawValue: k.flags)
            }
            for e in [down, up] {
                e.setIntegerValueField(.eventSourceUserData, value: OwnEvents.userData)
                e.post(tap: .cghidEventTap)
            }
            Thread.sleep(forTimeInterval: 0.008)
        }
    }
}

// In an extension, so the class (and its tap callback) does not become main-actor isolated.
extension KeyboardHold: KeyboardHolding {}
