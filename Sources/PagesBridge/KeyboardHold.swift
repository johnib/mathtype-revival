import Carbon.HIToolbox
import AppKit
import CoreGraphics
import Foundation
import Diagnostics

/// Holds back the user's keys while a commit types into Pages (#96).
///
/// A commit takes about 2 s (paste, Backspace, Shift+Left, Baseline Shift through AX, Right,
/// Baseline Shift 0 at the caret). Keys the user typed in that time went in between our keys:
/// the text took the picture's Baseline Shift (too low), or was lost. While held, a session
/// event tap keeps every key press that is not ours; `release` types them again, in order,
/// after the commit, at the caret right after the picture.
@MainActor
public protocol KeyboardHolding {
    /// `keepAppKeys`: also keep keys our own app gets while a window of ours is key (the editor
    /// is closing, #181). Without it, an open editor (File > Update) keeps its keys.
    /// Holds nest: each hold has its own release, and only the last release types the keys
    /// (a close during File > Update, #203).
    func hold(keepAppKeys: Bool)
    func release()
    /// `toEditor`: the held keys are for our open editor, which has the keyboard again (File >
    /// Update). They go only to it, shortcuts too.
    func release(toEditor: Bool)
    /// The held keys go nowhere, with a beep: there is no safe place for them.
    func releaseWithoutTyping()
    /// From now on a press of a start key starts the hold itself, before our app handles it.
    /// `editorIsKey` false: our window asked for the keyboard, and it is not known if it gets it. Then
    /// only a press that macOS sends to our app counts.
    func arm(editorIsKey: Bool)
    func disarm()
    /// The counts of the last hold that ended (#320); a default gives nil.
    var lastCounts: (kept: Int, droppedShortcuts: Int)? { get }
}

public extension KeyboardHolding {
    func hold() { hold(keepAppKeys: false) }
    func release(toEditor: Bool) { release() }
    func releaseWithoutTyping() { release() }
    func arm() { arm(editorIsKey: true) }
    func arm(editorIsKey: Bool) {}
    func disarm() {}
    /// The counts of the last hold that ended: keys typed again and shortcuts dropped
    /// (#320). Counts only, never the keys. nil: not known.
    var lastCounts: (kept: Int, droppedShortcuts: Int)? { nil }
}

/// Marks our own key events (KeySender), so the hold lets them through.
public enum OwnEvents {
    public static let userData: Int64 = 0x4D54_5256 // "MTRV"

    public static func isOurs(_ e: CGEvent) -> Bool { e.getIntegerValueField(.eventSourceUserData) == userData }
}

/// A key the user pressed while the keyboard was held.
public struct HeldKey: Equatable, Sendable {
    /// The characters it typed; nil for keys that type none (arrows, Delete, Return) and for
    /// shortcuts (Cmd or Control), which the hold drops (#113).
    public var text: String?
    public var keyCode: CGKeyCode
    public var flags: UInt64

    public init(text: String?, keyCode: CGKeyCode, flags: UInt64) {
        self.text = text
        self.keyCode = keyCode
        self.flags = flags
    }

    /// From a key-down event, as it was typed (the characters are read when it comes in).
    /// `layout`: the keyboard layout (read on the main thread; TIS is main-thread only).
    public init(_ e: CGEvent, layout: Data? = nil) {
        let code = CGKeyCode(e.getIntegerValueField(.keyboardEventKeycode))
        let shortcut = !e.flags.intersection([.maskCommand, .maskControl]).isEmpty
        let s = layout.flatMap { Self.ownText(of: e, layout: $0) ?? Self.translate(code, flags: e.flags, layout: $0) }
            ?? Self.string(of: e)
        self.init(text: shortcut || !Self.isPrintable(s) ? nil : s, keyCode: code, flags: e.flags.rawValue)
    }

    private static func string(of e: CGEvent) -> String {
        var n = 0
        var chars = [UniChar](repeating: 0, count: 64)
        e.keyboardGetUnicodeString(maxStringLength: chars.count, actualStringLength: &n, unicodeString: &chars)
        return String(utf16CodeUnits: chars, count: n)
    }

    /// The event's own string when its key does not type that on `layout`: a program gave the event
    /// its text, with any key code (a text expander, and our own keys typed again). Else nil: the
    /// string of a real key follows the session's modifier state, which has our Shift while we send
    /// Shift+Left ("a" came out as "A"), so the key and the event's own modifiers count.
    static func ownText(of e: CGEvent, layout: Data) -> String? {
        let s = string(of: e)
        let code = CGKeyCode(e.getIntegerValueField(.keyboardEventKeycode))
        let typed = [e.flags.union(.maskShift), e.flags.subtracting(.maskShift)]
            .map { translate(code, flags: $0, layout: layout) }
        return isPrintable(s) && !typed.contains(s) ? s : nil
    }

    /// A Cmd or Control shortcut.
    var isShortcut: Bool { !CGEventFlags(rawValue: flags).intersection([.maskCommand, .maskControl]).isEmpty }

    /// Cmd+Q, with any other modifiers, or one of `system` (`KeyboardHold.systemShortcuts`).
    func isSystemShortcut(_ system: Set<[Int]>) -> Bool {
        let f = CGEventFlags(rawValue: flags)
        let mods = [(CGEventFlags.maskCommand, cmdKey), (.maskShift, shiftKey), (.maskAlternate, optionKey),
                    (.maskControl, controlKey), (.maskSecondaryFn, KeyboardHold.carbonFn)]
            .reduce(0) { f.contains($1.0) ? $0 | $1.1 : $0 }
        return (Int(keyCode) == kVK_ANSI_Q && f.contains(.maskCommand)) || system.contains([Int(keyCode), mods])
    }

    /// Text, not a control key (Return, Delete) or a function key (arrows: U+F700...).
    static func isPrintable(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F && !(0xF700...0xF8FF).contains($0.value) }
    }

    /// The current keyboard layout (main thread).
    @MainActor
    public static func currentLayout() -> Data? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        return Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
    }

    /// The characters `code` types on `layout` with `flags` (no dead keys).
    static func translate(_ code: CGKeyCode, flags: CGEventFlags, layout: Data) -> String? {
        var dead: UInt32 = 0
        return translate(code, flags: flags, layout: layout, deadKeys: false, state: &dead)
    }

    /// The same with the layout's dead keys: a dead key (Option+E) returns "" and sets
    /// `state`; the next key gives the composed character (é) and clears it.
    static func translate(_ code: CGKeyCode, flags: CGEventFlags, layout: Data, deadKeys: Bool,
                          state dead: inout UInt32) -> String? {
        var mods: UInt32 = 0
        if flags.contains(.maskShift) { mods |= UInt32(shiftKey >> 8) }
        if flags.contains(.maskAlphaShift) { mods |= UInt32(alphaLock >> 8) }
        if flags.contains(.maskAlternate) { mods |= UInt32(optionKey >> 8) }
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        let options = deadKeys ? OptionBits(0) : OptionBits(kUCKeyTranslateNoDeadKeysBit)
        let status = layout.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return UCKeyTranslate(base.assumingMemoryBound(to: UCKeyboardLayout.self), code, UInt16(kUCKeyActionDown),
                                  mods, UInt32(LMGetKbdType()), options,
                                  &dead, chars.count, &length, &chars)
        }
        guard status == noErr else { return nil }
        if length == 0 { return dead != 0 ? "" : nil }
        return String(utf16CodeUnits: chars, count: length)
    }
}

/// What the tap does with one event: ours and everything that is not a key pass; the
/// user's key presses are kept; their key-ups and modifier changes are dropped.
enum HoldDecision: Equatable { case pass, keep, drop }

func holdDecision(type: CGEventType, ours: Bool, hotKey: Bool = false) -> HoldDecision {
    if ours { return .pass }
    // Our Cmd+E goes to its Carbon hot key: dropped as a shortcut, a Cmd+E typed right after
    // Close and Return was lost; the hot key waits for the commit itself (#138).
    if hotKey, type == .keyDown || type == .keyUp { return .pass }
    switch type {
    case .keyDown: return .keep
    case .keyUp: return .drop
    // The user's modifier changes always pass: a dropped Shift up left Shift down for the
    // next app ("xy" came out "Xy", #198). Held key presses carry their own flags.
    case .flagsChanged: return .pass
    default: return .pass
    }
}

/// The real hold: an event tap (`LiveSystem`) that keeps the user's keys.
public final class KeyboardHold: @unchecked Sendable {
    private let lock = NSLock()
    private var keptKeys: [HeldKey] = []
    /// How many of them, from the start, our app got itself (`keepLocal`). They were typed before
    /// the tap was up, so before all that the tap keeps.
    private var fromOurApp = 0
    private var tap: (any EventTap)?
    /// Between hold and release (also when the tap could not be made).
    private var holding = false
    /// Holds not yet released; the last release ends the hold (#203). 0 while held: the tap
    /// started the hold at a start key, and its handler on the main thread has not taken it yet.
    private var depth = 0
    /// The tap stays up between holds, and a start key starts the hold in the tap itself (the
    /// open hold while Cmd+E is ours, #207, #213; a commit's hold while the editor has the keyboard).
    private var armed = false
    /// Armed for a window that may not have the keyboard: see `arm`.
    private var armedForOurAppOnly = false
    /// The app that macOS sent the start key to (0: not known), while the handler has not taken the hold.
    private var startTarget: pid_t = 0
    /// The start key that is still down. The tap stays up for it, also after the hold: after a Cmd+W held
    /// longer than the close, the repeats went to Pages and closed the document window.
    private var startKeyDown: CGKeyCode?
    /// The keys that start the hold while armed: our Cmd+E, or for a commit Cmd+S and Cmd+W.
    public var isStartKey: @Sendable (CGEvent) -> Bool = { KeyboardHold.isHotKey($0) }
    /// Start key presses that started a hold; the handler takes the last one.
    private var startKeyHolds = 0
    /// While armed: sees the start keys that our app gets.
    private var startKeyMonitor: Any?
    /// A hold the tap started that the hot key handler has not taken by then ends: the hot
    /// key did not come (turned off just then), the keys go on to the front app. Only time the
    /// main thread was free counts: the handler runs there too, after a commit's AX wait (#240).
    public var unclaimedAfter: TimeInterval = 1
    /// The clock for that count (tests move it to stand for a blocked main thread).
    @MainActor var now: () -> ContinuousClock.Instant = { .now }
    private var keepAppKeys = false
    /// After a close's hold: keys our app still gets with no window of ours key go on to Pages
    /// at once (they were typed for it; our app handled them late, #181).
    private var forwarding = false
    /// Catches the keys our own app gets while held (#181).
    private var localMonitor: Any?
    private var layout: Data?
    /// A dead key typed while held, waiting for the next key (#113).
    private var deadKeyState: UInt32 = 0
    private var deadKeyPending = false
    /// Shortcuts typed while held: dropped, not typed again (#113).
    private var droppedShortcuts = 0
    private var counts: (kept: Int, droppedShortcuts: Int)?
    /// The counts of the last hold that ended (#320).
    public var lastCounts: (kept: Int, droppedShortcuts: Int)? { lock.withLock { counts } }
    /// Types the held keys again (tests replace it; nil: `type`, one key at a time, each only
    /// while an allowed app is in front).
    public var replay: (@MainActor ([HeldKey]) -> Void)?
    /// The front app, as of the last switch the main run loop got (tests replace it). For the tap,
    /// which then follows the switches.
    public var frontmost: @MainActor () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    /// The app that has the keyboard now, asked live (tests replace it). For the keys typed again:
    /// `frontmost` can still say Pages after a switch, and they went to the other app.
    public var keyboardApp: @MainActor () -> pid_t? = { KeyboardFocus.pid() }
    /// The apps the held keys may go to (PagesHost: its Pages, and our app). The keys are posted
    /// to the front app, so with another app in front they would go there: they are kept out,
    /// with a beep (#186). They do not wait for Pages to come back: the caret or the selection can
    /// be another one then, and the keys would go into, or over, the wrong text. nil: any app.
    public var allowedFront: (@MainActor (pid_t) -> Bool)?

    /// The hold for the keys typed between Cmd+E and the editor window (#168): shortcuts kept
    /// for the editor, Cmd+E too (superscript there), and only keys for Pages or our app
    /// (#216). `isPages`: whether a pid is Pages.
    @MainActor
    public static func forOpen(isPages: @escaping @MainActor (pid_t) -> Bool = {
        NSRunningApplication(processIdentifier: $0)?.bundleIdentifier == Pages.bundleID
    }) -> KeyboardHold {
        let h = KeyboardHold()
        h.keepsShortcuts = true
        h.passesHotKey = false
        let me = ProcessInfo.processInfo.processIdentifier
        h.allowedFront = { $0 == me || isPages($0) }
        return h
    }

    @MainActor
    func frontIsAllowed() -> Bool {
        guard let allowedFront else { return true }
        return keyboardApp().map(allowedFront) ?? false
    }

    /// Our app has the keyboard now, asked live (tests replace it): with Fast Insert the front
    /// app is Pages all the time.
    public var editorHasKeyboard: @MainActor () -> Bool = { KeyboardFocus.pid() == getpid() }

    /// Types `keys` again while an allowed app is in front (`toEditor`: while our editor has the
    /// keyboard); stops with a beep when not.
    @MainActor
    func deliver(_ keys: [HeldKey], toEditor: Bool = false) {
        guard !keys.isEmpty else { return }
        func mayType() -> Bool { toEditor ? editorHasKeyboard() : frontIsAllowed() }
        if let replay {
            if mayType() { replay(keys) } else { keptOut(keys.count) }
            return
        }
        for (i, k) in keys.enumerated() {
            guard mayType() else { keptOut(keys.count - i); return }
            // Not marked as ours for the editor: after a held Cmd+W the rest is for Pages, and
            // the close's hold must keep it (#181).
            Self.type([k], marked: !toEditor)
        }
    }

    @MainActor
    private func keptOut(_ n: Int) {
        Diag.log(.keyhold, .notice, "key hold: \(n) keys not typed: another app has the keyboard")
        beep()
    }
    /// Says that held shortcuts were dropped (tests replace it).
    public var beep: @MainActor () -> Void = { NSSound.beep() }
    public private(set) var timeouts = 0

    /// Keep Cmd and Control shortcuts too (they are dropped by default, #113). On for the
    /// keys typed between Cmd+E and the editor window: they are for the editor (#168).
    public var keepsShortcuts = false
    /// Let our Cmd+E through to its hot key (the commit's hold, #138). Off for the open: a
    /// Cmd+E typed while the editor opens is superscript, for the editor (#168).
    public var passesHotKey = true

    /// The shortcuts that macOS takes for itself and that are on now (tests replace it): the key code and
    /// the Carbon modifiers of each one.
    public var systemShortcuts: @MainActor () -> Set<[Int]> = { KeyboardHold.enabledSystemShortcuts() }

    public init() {}

    var isHolding: Bool { lock.withLock { holding } }
    public var kept: [HeldKey] { lock.withLock { keptKeys } }

    @MainActor
    public func hold(keepAppKeys: Bool) {
        // Held already (Cmd+W while File > Update runs): one more release to wait for. A close
        // keeps our app's keys from now on (#181).
        // Held by the tap since the start key (armed): take it over, with its keys.
        let (nested, fromTap) = lock.withLock { () -> (Bool, Bool) in
            guard holding else { return (false, false) }
            if keepAppKeys { self.keepAppKeys = true }
            depth += 1
            return (depth > 1, depth == 1)
        }
        if nested { return }
        if !fromTap {
            lock.withLock { depth = 1 }
            beginHolding(keepAppKeys: keepAppKeys)
        }
        watchFront()
        let fromClose = keepAppKeys
        Diag.log(.keyhold, .info, "key hold: on (for a close: \(fromClose))")
        // A key typed with Cmd+W can already be on its way to our app when the tap starts: it
        // would be lost there (#181). Keep it like the others.
        lock.withLock { forwarding = false }
        if let m = localMonitor { NSEvent.removeMonitor(m) }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let ourWindowIsKey = MainActor.assumeIsolated { NSApp.keyWindow?.isVisible == true }
            return self?.keepLocal(e, ourWindowIsKey: ourWindowIsKey) ?? e
        }
        let layout = HeldKey.currentLayout()
        lock.withLock {
            if !fromTap {
                keptKeys = []
                fromOurApp = 0
                deadKeyState = 0
                deadKeyPending = false
                droppedShortcuts = 0
            }
            self.layout = layout
        }
        startTap()
    }

    /// A commit's hold, while the editor has the keyboard: the letters typed right after Cmd+S or
    /// Cmd+W were on their way to our app before its main thread started the hold; some were lost
    /// and some came out after later ones.
    ///
    /// While Cmd+E is ours (the open hold): the tap is up between holds, and the Cmd+E press
    /// starts the hold in the tap. The hot key handler runs later, on the main thread: keys
    /// typed in the same instant had already gone to Pages when its hold began (#207, #213).
    @MainActor
    public func arm(editorIsKey: Bool) {
        beginArmed()
        lock.withLock { armedForOurAppOnly = !editorIsKey }
        // Keys for another app pass from the Cmd+E press on, before the hot key handler takes
        // the hold (#216).
        watchFront()
        let layout = HeldKey.currentLayout()
        lock.withLock { if !holding { self.layout = layout } }
        startTap()
        guard startKeyMonitor == nil else { return }
        startKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, let cg = e.cgEvent, self.isStartKey(cg) else { return }
                // After the app handled the press; not inside a loop that this runs (tracking).
                RunLoop.main.perform(inModes: [.default]) { [weak self] in
                    MainActor.assumeIsolated { self?.startKeyWasHandled() }
                }
            }
            return e
        }
    }

    /// Our app handled a start key. If no commit took the hold over (an empty equation, a commit
    /// that still ends), the keys go on now, not only after `unclaimedAfter`.
    @MainActor
    func startKeyWasHandled() {
        guard lock.withLock({ holding && depth == 0 }) else { return }
        release(toEditor: editorHasKeyboard())
    }

    /// Start keys are not ours now: the tap goes once no hold needs it.
    @MainActor
    public func disarm() {
        let (notHeld, stop) = lock.withLock { () -> (Bool, Bool) in
            armed = false
            return (!holding, !holding && startKeyDown == nil)
        }
        if let m = startKeyMonitor { NSEvent.removeMonitor(m) }
        startKeyMonitor = nil
        if notHeld { stopWatchingFront() }
        if stop { stopTap() }
    }

    /// The armed state without the tap (arm, and tests).
    func beginArmed() { lock.withLock { armed = true } }

    /// The state of the last event tap any hold made (Copy Diagnostics, #328).
    public enum TapState: String, Sendable { case notUsedYet = "not used yet", ready, unavailable }
    private static let tapStateLock = NSLock()
    nonisolated(unsafe) private static var lastTapState = TapState.notUsedYet
    public static var tapState: TapState { tapStateLock.withLock { lastTapState } }
    static func setTapState(_ s: TapState) { tapStateLock.withLock { lastTapState = s } }

    /// Starts the tap, unless it is up.
    private func startTap() {
        guard lock.withLock({ tap == nil }) else { return }
        if let t = LiveSystem.input.startTap({ [self] in handle($0, $1) }) {
            lock.withLock { tap = t }
            Self.setTapState(.ready)
        } else {
            Self.setTapState(.unavailable)
            // No tap: the hold cannot keep keys. A fault in the log and an error report (#318).
            Lifecycle.shared.tapUnavailable()
        }
    }

    /// Stops the tap.
    private func stopTap() {
        let t = lock.withLock { () -> (any EventTap)? in
            defer { tap = nil }
            return tap
        }
        t?.stop()
    }

    func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.withLock {
                timeouts += 1
                tap?.enable()
            }
            DispatchQueue.main.async { Diag.log(.keyhold, .error, "key hold: macOS turned the event tap off; on again") }
            return Unmanaged.passUnretained(event)
        }
        if !OwnEvents.isOurs(event), isRepeatOfTheStartKey(type, event) { return nil }
        // Armed: the start key goes on to its handler and starts the hold; until then every event
        // passes.
        if type == .keyDown, !OwnEvents.isOurs(event), isStartKey(event) {
            if isForThisHold(event) {
                lock.withLock { startKeyDown = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode)) }
            }
            // Held down: no repeat starts a second commit, now or after the hold.
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0, isForThisHold(event) { return nil }
            if let n = startAtStartKey(event) {
                DispatchQueue.main.async { Diag.log(.keyhold, .info, "key hold: on at the key press") }
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated { self?.endUnclaimed(n, free: 0) }
                }
                return Unmanaged.passUnretained(event)
            }
        }
        if !lock.withLock({ holding }) { return Unmanaged.passUnretained(event) }
        switch decide(type, event) {
        case .pass: return Unmanaged.passUnretained(event)
        case .drop: return nil
        case .keep:
            take(event)
            return nil
        }
    }

    /// The start key repeats, also without its Cmd, which can be up first. Its key-up ends that. So does the
    /// next key that goes down, should the key-up be missed: macOS repeats only the last key.
    private func isRepeatOfTheStartKey(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard type == .keyDown || type == .keyUp else { return false }
        let code = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let repeats = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let (drop, ended) = lock.withLock { () -> (Bool, Bool) in
            guard let down = startKeyDown else { return (false, false) }
            if type == .keyDown, repeats { return (code == down, false) }
            guard type == .keyDown || code == down else { return (false, false) }
            startKeyDown = nil
            return (false, true)
        }
        if ended { DispatchQueue.main.async { [weak self] in self?.stopTapIfNotNeeded() } }
        return drop
    }

    private func stopTapIfNotNeeded() {
        if lock.withLock({ !armed && !holding && startKeyDown == nil }) { stopTap() }
    }

    /// The event's own target, set by the system for each key: live, unlike the front app we learn
    /// from a notification on the main run loop (#197). 0: not known.
    private static func target(of event: CGEvent) -> pid_t {
        pid_t(truncatingIfNeeded: event.getIntegerValueField(.eventTargetUnixProcessID))
    }

    /// `event` (a start key) is one for this hold, armed or held, and not another app's.
    private func isForThisHold(_ event: CGEvent) -> Bool {
        let target = Self.target(of: event)
        return lock.withLock {
            guard armed || holding, frontAllowedNow else { return false }
            guard target > 0 else { return true }
            return allowedTargets?.contains(target) != false && (holding || !armedForOurAppOnly || target == getpid())
        }
    }

    /// Armed and not held: the hold starts now (the number of this start), else nil.
    private func startAtStartKey(_ event: CGEvent) -> Int? {
        guard isForThisHold(event) else { return nil }
        return lock.withLock {
            guard armed, !holding else { return nil }
            startTarget = Self.target(of: event)
            holding = true
            depth = 0
            keptKeys = []
            fromOurApp = 0
            deadKeyState = 0
            deadKeyPending = false
            droppedShortcuts = 0
            startKeyHolds += 1
            return startKeyHolds
        }
    }

    /// The hold that start key press `n` started, if its handler never took it in
    /// `unclaimedAfter` of free main-thread time (`free` so far). Counted in short steps: a step
    /// that comes late means the main thread was blocked (a commit's AX wait), and the hot key
    /// event may be waiting behind it, so the count starts again (#240).
    @MainActor
    private func endUnclaimed(_ n: Int, free: TimeInterval) {
        guard lock.withLock({ holding && depth == 0 && startKeyHolds == n }) else { return }
        if free >= unclaimedAfter {
            Diag.log(.keyhold, .notice, "key hold: hold not taken by the handler of its key")
            release(toEditor: editorHasKeyboard())
            return
        }
        let step = min(0.1, unclaimedAfter / 2)
        let start = now()
        DispatchQueue.main.asyncAfter(deadline: .now() + step) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let took = (self.now() - start) / .seconds(1)
                self.endUnclaimed(n, free: took > step + 0.1 ? 0 : free + took)
            }
        }
    }

    /// What the tap does with `event`.
    func decide(_ type: CGEventType, _ event: CGEvent) -> HoldDecision {
        // Another app in front (the user switched right after Cmd+W): its keys are its own,
        // not for Pages. They pass at once and are never typed into Pages later (#191).
        if !lock.withLock({ frontAllowedNow }) { return .pass }
        let target = Self.target(of: event)
        if target > 0 {
            let (allowed, start) = lock.withLock { (allowedTargets, depth == 0 ? startTarget : 0) }
            if let allowed, !allowed.contains(target) { return .pass }
            // Our app has not handled the start key yet (it can hang): the user went from the editor to
            // Pages, or the other way.
            if start > 0, target != start { return .pass }
        }
        // The hot key's key-up always passes: with it dropped, the next Cmd+E did not fire the
        // hot key (seen on screen, #207). A key-up alone types nothing.
        if type == .keyUp, event.getIntegerValueField(.keyboardEventKeycode) == kVK_ANSI_E { return .pass }
        return holdDecision(type: type, ours: OwnEvents.isOurs(event), hotKey: passesHotKey && Self.isHotKey(event))
    }

    /// The front app while held is one the keys are for (`allowedFront`). Read by the tap.
    private var frontAllowedNow = true
    /// The pids the held keys are for (from `allowedFront`, read at hold), nil: any.
    private var allowedTargets: Set<pid_t>?
    private var activationObserver: NSObjectProtocol?

    /// For tests: the pids the held keys are for.
    func setAllowedTargets(_ pids: Set<pid_t>?) { lock.withLock { allowedTargets = pids } }

    /// The front app changed to `pid` (nil: none).
    @MainActor
    func noteFront(_ pid: pid_t?) {
        let allowed = allowedFront.map { check in pid.map(check) ?? false } ?? true
        lock.withLock { frontAllowedNow = allowed }
    }

    @MainActor
    private func watchFront() {
        noteFront(frontmost())
        let targets = allowedFront.map { check in
            Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier).filter(check) + [getpid()])
        }
        lock.withLock { allowedTargets = targets }
        if activationObserver == nil {
            activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                MainActor.assumeIsolated { self?.noteFront(pid) }
            }
        }
    }

    @MainActor
    private func stopWatchingFront() {
        if let o = activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        activationObserver = nil
        lock.withLock {
            frontAllowedNow = true
            allowedTargets = nil
        }
    }

    /// The app's hot key, Cmd+E (AppDelegate registers it): it is not held.
    static func isHotKey(_ event: CGEvent) -> Bool {
        let mods = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        return event.getIntegerValueField(.keyboardEventKeycode) == kVK_ANSI_E && mods == .maskCommand
    }

    /// The Fn flag in Carbon modifiers: the arrow keys and the F keys have it.
    static let carbonFn = 0x20000

    /// Cmd+Tab, Cmd+Space, the screenshots, Mission Control...: System Settings > Keyboard > Shortcuts.
    @MainActor
    static func enabledSystemShortcuts() -> Set<[Int]> {
        var list: Unmanaged<CFArray>?
        let always: Set = [[kVK_Tab, cmdKey], [kVK_Tab, cmdKey | shiftKey]]
        guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return always }
        return always.union(all.compactMap {
            guard $0[kHISymbolicHotKeyEnabled] as? Bool == true, let code = $0[kHISymbolicHotKeyCode] as? Int,
                  let mods = $0[kHISymbolicHotKeyModifiers] as? Int else { return nil }
            return [code, mods]
        })
    }

    /// Cmd+S and Cmd+W, for a commit's hold: by the character (as the menu finds them) or by the key
    /// (a layout with no Latin letters). One too many does no harm: its hold ends at once.
    static func isCommitKey(_ event: CGEvent) -> Bool {
        let mods = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        guard mods == .maskCommand else { return false }
        if [kVK_ANSI_S, kVK_ANSI_W].contains(Int(event.getIntegerValueField(.keyboardEventKeycode))) { return true }
        var n = 0
        var c: UniChar = 0
        event.keyboardGetUnicodeString(maxStringLength: 1, actualStringLength: &n, unicodeString: &c)
        return n == 1 && ["s", "w"].contains(String(utf16CodeUnits: [c], count: 1).lowercased())
    }

    /// Keeps one key press of the user's. Cmd and Control shortcuts are dropped at the release,
    /// unless it is to our editor: typed again into Pages after the commit, Cmd+Z would undo our
    /// insert and Cmd+S would save (#113). Text goes
    /// through the layout's dead keys, so Option+E, E comes back as é.
    func take(_ event: CGEvent) {
        let code = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        // Not for the open's hold: a second Cmd+E is superscript.
        let startsACommit = isStartKey(event) && !keepsShortcuts
        lock.withLock {
            // Cmd+S again and again: one more Update after this one does it.
            if startsACommit, let last = keptKeys.last, last.isShortcut, last.keyCode == code { return }
            if !event.flags.intersection([.maskCommand, .maskControl]).isEmpty {
                keptKeys.append(HeldKey(event, layout: layout))
                return
            }
            guard let layout else {
                keptKeys.append(HeldKey(event))
                return
            }
            var state = deadKeyState
            let afterDeadKey = deadKeyPending
            let text = HeldKey.translate(code, flags: event.flags, layout: layout, deadKeys: true, state: &state)
            deadKeyState = state
            deadKeyPending = text == ""
            if deadKeyPending { return } // a dead key: wait for the next key
            var key = HeldKey(event, layout: layout)
            if let text, HeldKey.isPrintable(text),
               afterDeadKey || HeldKey.ownText(of: event, layout: layout) == nil { key.text = text }
            keptKeys.append(key)
        }
    }

    /// A dead key left at the end: its accent alone (the layout's dead key + space).
    private func flushDeadKey() {
        defer {
            deadKeyState = 0
            deadKeyPending = false
        }
        guard deadKeyPending, let layout else { return }
        var state = deadKeyState
        if let t = HeldKey.translate(CGKeyCode(kVK_Space), flags: [], layout: layout, deadKeys: true, state: &state),
           !t.isEmpty {
            keptKeys.append(HeldKey(text: t, keyCode: CGKeyCode(kVK_Space), flags: 0))
        }
    }

    /// The keyboard layout for the held keys (hold reads the current one).
    func use(layout: Data?) { lock.withLock { self.layout = layout } }

    /// The held state without the tap (hold, and tests).
    @MainActor
    func beginHolding(keepAppKeys: Bool = false) {
        lock.withLock {
            holding = true
            self.keepAppKeys = keepAppKeys
        }
    }

    /// A key our app got while held: kept (nil) when no window of ours is key (the editor
    /// closed), else passed on (File > Update: the editor keeps its keys). Our own events pass.
    func keepLocal(_ e: NSEvent, ourWindowIsKey: Bool) -> NSEvent? {
        if let cg = e.cgEvent, OwnEvents.isOurs(cg) { return e }
        let (held, forward) = lock.withLock { (holding && (keepAppKeys || !ourWindowIsKey), forwarding && !ourWindowIsKey) }
        if !held && forward {
            guard e.modifierFlags.intersection([.command, .control]).isEmpty else { return e }
            let chars = e.characters ?? ""
            Diag.log(.keyhold, .info, "key hold: a late key typed into Pages")
            let key = HeldKey(text: HeldKey.isPrintable(chars) ? chars : nil, keyCode: e.keyCode,
                              flags: UInt64(e.modifierFlags.rawValue))
            MainActor.assumeIsolated { deliver([key]) }
            return nil
        }
        guard held else { return e }
        // AppKit already made the characters (exact, composed): keep them as they are.
        let chars = e.characters ?? ""
        let shortcut = !e.modifierFlags.intersection([.command, .control]).isEmpty // as in take (#113)
        let key = HeldKey(text: shortcut || !HeldKey.isPrintable(chars) ? nil : chars, keyCode: e.keyCode,
                          flags: UInt64(e.modifierFlags.rawValue))
        lock.withLock {
            keptKeys.insert(key, at: fromOurApp)
            fromOurApp += 1
        }
        return nil
    }

    @MainActor
    public func release() { release(toEditor: false) }

    @MainActor
    public func release(toEditor: Bool) { release(toEditor: toEditor, typing: true) }

    @MainActor
    public func releaseWithoutTyping() { release(toEditor: false, typing: false) }

    @MainActor
    private func release(toEditor: Bool, typing: Bool) {
        // An earlier hold is still running: its release types the keys (#203).
        let outer = lock.withLock { () -> Bool in
            guard depth > 1 else { depth = 0; return false }
            depth -= 1
            return true
        }
        if outer { return }
        // Armed: the next hold can start at any start key; it follows the front app (#216).
        if !lock.withLock({ armed }) { stopWatchingFront() }
        // A close's hold: keep the monitor a little longer for keys our app gets late (#181).
        if let m = localMonitor {
            if typing, lock.withLock({ keepAppKeys }) {
                lock.withLock { forwarding = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if self.lock.withLock({ self.holding }) { return } // a new hold uses it
                        self.lock.withLock { self.forwarding = false }
                        NSEvent.removeMonitor(m)
                        if self.localMonitor as AnyObject? === m as AnyObject { self.localMonitor = nil }
                    }
                }
            } else {
                NSEvent.removeMonitor(m)
                localMonitor = nil
            }
        }
        let system = systemShortcuts()
        let (keys, dropped, keepTap) = lock.withLock { () -> ([HeldKey], Int, Bool) in
            holding = false
            keepAppKeys = false
            flushDeadKey()
            let all = keptKeys.count
            // A shortcut of macOS, or a Quit, would come after the user has gone on.
            keptKeys.removeAll { $0.isShortcut && (!keepsShortcuts && !toEditor || $0.isSystemShortcut(system)) }
            droppedShortcuts += all - keptKeys.count
            let r = (keptKeys, droppedShortcuts, armed || startKeyDown != nil)
            keptKeys = []
            fromOurApp = 0
            droppedShortcuts = 0
            return r
        }
        if !keepTap { stopTap() }
        guard typing else {
            lock.withLock { counts = (0, dropped) }
            Diag.log(.keyhold, .notice, "key hold: off, \(keys.count) keys dropped after a failure, \(dropped) shortcuts dropped")
            if !keys.isEmpty || dropped > 0 { beep() }
            return
        }
        lock.withLock { counts = (keys.count, dropped) }
        // Counts only: the keys themselves are the user's text.
        Diag.log(.keyhold, .info, "key hold: off, \(keys.count) keys typed again, \(dropped) shortcuts dropped")
        deliver(keys, toEditor: toEditor)
        if dropped > 0 { beep() }
    }

    /// Text as Unicode strings with no modifiers (exact characters, whatever the modifier
    /// state is now); other keys as the same key and modifiers. A short gap between keys.
    /// `marked`: as our own keys (`OwnEvents`), so no hold keeps them.
    @MainActor
    public static func type(_ keys: [HeldKey], marked: Bool = true) {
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
                if marked { e.setIntegerValueField(.eventSourceUserData, value: OwnEvents.userData) }
                LiveSystem.input.post(e, to: nil)
            }
            Thread.sleep(forTimeInterval: 0.008)
        }
    }
}

// In an extension, so the class (and its tap callback) does not become main-actor isolated.
extension KeyboardHold: KeyboardHolding {}
