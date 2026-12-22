// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Carbon.HIToolbox
import AppKit
import CoreGraphics
import Foundation
import Diagnostics
import EditorUI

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
    /// The last key typed so far is a dead key (Option+E): the hold makes the letter when the next key comes.
    var waitsForTheNextKey: Bool { get }
    /// From now on until the release, only a key for our own app is kept, not one for Pages.
    func keepOnlyOurKeys()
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
    var waitsForTheNextKey: Bool { false }
    func keepOnlyOurKeys() {}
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

    public static func isOurs(_ e: CGEvent) -> Bool { e.getIntegerValueField(.eventSourceUserData) & 0xFFFF_FFFF == userData }

    /// The mark for one event that types a held key again: ours, with its own number. The tap knows by it
    /// when the last one has passed.
    static func nextMark() -> Int64 {
        lock.withLock {
            count = (count + 1) & 0x7FFF_FFFF
            return count << 32 | userData
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var count: Int64 = 0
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

    /// The text that a program gave the event, with any key code (a text expander, and our own keys typed again).
    /// nil: the key and the event's own modifiers count.
    ///
    /// The string of a real key is no proof. It follows the modifier state of the session: with our Shift+Left
    /// under way "a" came as "A", and after a Cmd+W the first letter of a Hebrew layout came as the "a" that its
    /// key has with Cmd. So when the key has that character with other modifiers, the string counts only if a
    /// program has set it.
    ///
    /// Not known: a program that passes on a press of the keyboard with a string of its own. When that is another
    /// character of the same key, the key counts.
    static func ownText(of e: CGEvent, layout: Data) -> String? {
        let s = string(of: e)
        let code = CGKeyCode(e.getIntegerValueField(.keyboardEventKeycode))
        guard isPrintable(s), translate(code, flags: e.flags, layout: layout) != s else { return nil }
        let modifiers: [CGEventFlags] = [.maskShift, .maskAlternate, .maskCommand, .maskControl]
        let isOfTheKey = (0..<16).contains { n in
            let flags = CGEventFlags(modifiers.enumerated().filter { n & 1 << $0.offset != 0 }.map(\.element))
            return translate(code, flags: flags.union(e.flags.intersection(.maskAlphaShift)), layout: layout) == s
        }
        return isOfTheKey && !hasStringOfAProgram(e) ? nil : s
    }

    /// A program sent the event, and with a string that it has set. macOS puts a string in each key event; to set
    /// the same one again changes only an event with that one.
    private static func hasStringOfAProgram(_ e: CGEvent) -> Bool {
        guard e.getIntegerValueField(.eventSourceUnixProcessID) != 0, let again = e.copy() else { return false }
        let s = Array(string(of: e).utf16)
        again.keyboardSetUnicodeString(stringLength: s.count, unicodeString: s)
        guard let a = e.data as Data?, let b = again.data as Data? else { return false }
        return a == b
    }

    /// A Cmd or Control shortcut.
    var isShortcut: Bool { !CGEventFlags(rawValue: flags).intersection([.maskCommand, .maskControl]).isEmpty }

    /// Cmd+Q, with any other modifiers, or one of `system` (`KeyboardHold.systemShortcuts`).
    func isSystemShortcut(_ system: Set<[Int]>) -> Bool {
        let f = CGEventFlags(rawValue: flags)
        let mods = [(CGEventFlags.maskCommand, cmdKey), (.maskShift, shiftKey), (.maskAlternate, optionKey),
                    (.maskControl, controlKey), (.maskSecondaryFn, KeyboardHold.carbonFn)]
            .reduce(0) { f.contains($1.0) ? $0 | $1.1 : $0 }
        return (keyCode == KeyLayout.lastSeen.commandKey(CGKeyCode(kVK_ANSI_Q)) && f.contains(.maskCommand)) || system.contains([Int(keyCode), mods])
    }

    /// Text, not a control key (Return, Delete) or a function key (arrows: U+F700...).
    static func isPrintable(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F && !(0xF700...0xF8FF).contains($0.value) }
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
        if flags.contains(.maskCommand) { mods |= UInt32(cmdKey >> 8) }
        if flags.contains(.maskControl) { mods |= UInt32(controlKey >> 8) }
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
    private let lock: NSLock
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
    /// The app that macOS sent the start key to, until our app gets the key or a commit takes the hold; then 0.
    /// 0 too: not known. While it is set, a key for another app goes past the held keys. Also our app, while
    /// the open waits for the key after a dead key (`keepOnlyOurKeys`).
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
    /// Such a hold ended: the tap has seen the start key, and nobody in the app got it (#614).
    @MainActor public var onUnclaimed: () -> Void = {}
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
    /// The dead key that waits: its key code and flags.
    private var deadKey = HeldKey(text: nil, keyCode: 0, flags: 0)
    /// The last key typed again was a dead key: the app composes it with the next key.
    private var appHasDeadKey = false
    /// The marks of the first and the last event of the refill; `lastPosted` is nil once the tap has seen it.
    private var firstPosted: Int64?
    private var lastPosted: Int64?
    /// Counts each time the tap has seen `lastPosted`.
    private let lastKeyPassed = DispatchSemaphore(value: 0)
    /// The refill is for our editor.
    private var refillsEditor = false
    /// The app that gets these keys, as macOS says at the tap: `keyboardApp` is not needed. nil: not known.
    private var refillTarget: pid_t?
    /// A key typed again was on its way to another app: the tap drops it and all after it.
    private var refillIsLost = false
    /// How many the tap has dropped so.
    private var lostKeys = 0
    /// After each key typed again. A sleep takes up to twice the time that it is given.
    var gap: TimeInterval = 0.004
    /// The longest wait for `lastKeyPassed`: macOS hides all keys from taps while a password field has the
    /// keyboard.
    var lastKeyWait: TimeInterval = 0.5
    /// The refill takes longer than `hurryAfter` when more keys come as fast as we type, or the question
    /// `keyboardApp` is slow: then the gap is shorter, and one answer counts for `hurryAnswer`.
    private static let hurryAfter: Duration = .seconds(1), hurryAnswer: Duration = .milliseconds(100)
    /// The last resort, for a program that never stops: from then on new keys pass, and the hold ends.
    private static let refillLimit: Duration = .seconds(10)
    private var takesNoMore = false
    /// Shortcuts typed while held: dropped, not typed again (#113). Only `release` changes it.
    private var droppedShortcuts = 0
    private var counts: (kept: Int, droppedShortcuts: Int)?
    /// The counts of the last hold that ended (#320).
    public var lastCounts: (kept: Int, droppedShortcuts: Int)? { lock.withLock { counts } }
    /// Types the held keys again (tests replace it; nil: `post`, one key at a time).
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
    func frontIsAllowed() -> Bool { allowedFrontApp() != nil }

    /// The app with the keyboard, when the held keys may go to it. 0: any app may have them.
    @MainActor
    private func allowedFrontApp() -> pid_t? {
        guard let allowedFront else { return 0 }
        return keyboardApp().flatMap { allowedFront($0) ? $0 : nil }
    }

    /// Our app has the keyboard now, asked live (tests replace it): with Fast Insert the front
    /// app is Pages all the time.
    public var editorHasKeyboard: @MainActor () -> Bool = { KeyboardFocus.pid() == getpid() }

    private enum RefillStep {
        /// `target`: the app that gets the keys now, nil when macOS has not told it.
        case type(HeldKey, target: pid_t?)
        case waitForLastKey, over, lost
    }

    /// The next step of the refill. One step for the tap: a key that it gets is kept before this look, or
    /// goes on after it, behind all of ours.
    private func nextStep(isDropped: (HeldKey) -> Bool) -> RefillStep {
        lock.withLock {
            if refillIsLost { return .lost }
            if keptKeys.isEmpty { keepDeadKey() }
            dropKept(isDropped)
            if !keptKeys.isEmpty { return .type(keptKeys.removeFirst(), target: refillTarget) }
            if lastPosted != nil { return .waitForLastKey }
            holding = false
            return .over
        }
    }

    /// Types the held keys again, in order, and ends the hold. The hold goes on in the meantime: a key that
    /// the user types now waits behind the others (it went past them before). The keys go out only while an
    /// allowed app has the keyboard (`toEditor`: our editor); when not, the rest is dropped with a beep.
    /// The tap sees which app each key goes to. Until macOS has told it, `keyboardApp` is asked for each
    /// key: with Pages that took about 70 ms each time.
    /// Returns the number of keys, without the shortcuts in `isDropped`, and how often it asked.
    @MainActor
    private func refill(toEditor: Bool, isDropped: (HeldKey) -> Bool) -> (keys: Int, questions: Int) {
        lock.withLock {
            refillsEditor = toEditor
            refillTarget = nil
            refillIsLost = false
            lostKeys = 0
            firstPosted = nil
        }
        let start = now()
        var count = 0
        var questions = 0
        var asked: ContinuousClock.Instant?
        var answer: pid_t?
        while true {
            let inHurry = now() - start > Self.hurryAfter
            if now() - start > Self.refillLimit { lock.withLock { takesNoMore = true } }
            switch nextStep(isDropped: isDropped) {
            case .over: return (count, questions)
            case .waitForLastKey: waitForLastKey()
            case .lost: return (count + dropTheRest(isDropped, more: 0), questions)
            case .type(let key, let target):
                count += 1
                let isAnswered = target != nil || inHurry && asked.map { now() - $0 < Self.hurryAnswer } == true
                if !isAnswered {
                    questions += 1
                    answer = toEditor ? editorHasKeyboard() ? getpid() : nil : allowedFrontApp()
                    guard answer != nil else { return (count + dropTheRest(isDropped, more: 1), questions) }
                    asked = now()
                }
                if let replay {
                    let more = lock.withLock { () -> [HeldKey] in
                        defer { keptKeys = [] }
                        return keptKeys
                    }
                    count += more.count
                    replay([key] + more)
                    continue
                }
                let events = Self.events(for: key, layout: (target ?? answer) == getpid() ? lock.withLock { layout } : nil)
                // Cmd+S or Cmd+W in the editor: the rest waits for its commit. The hold goes on as if the
                // tap had started it at this key.
                if toEditor, let down = events.first, isStartKey(down) {
                    let n = lock.withLock { startHold(target: 0) }
                    post(events, gap: gap)
                    endUnclaimed(n, free: 0)
                    return (count, questions)
                }
                post(events, gap: inHurry ? gap / 8 : gap)
                if count == 1 { waitForLastKey() } // now it is known if macOS tells the target
            }
        }
    }

    @MainActor
    private func waitForLastKey() {
        while lock.withLock({ lastPosted != nil }) {
            if lastKeyPassed.wait(timeout: .now() + lastKeyWait) == .timedOut { lock.withLock { lastPosted = nil } }
        }
    }

    /// Another app has the keyboard. Ends the hold; returns how many keys were still kept. `more`: dropped
    /// by the caller.
    @MainActor
    private func dropTheRest(_ isDropped: (HeldKey) -> Bool, more: Int) -> Int {
        waitForLastKey() // the tap keeps those on their way from the other app
        let (rest, lost) = lock.withLock { () -> (Int, Int) in
            holding = false
            keepDeadKey()
            dropKept(isDropped)
            defer { keptKeys = [] }
            return (keptKeys.count, lostKeys)
        }
        Diag.log(.keyhold, .notice, "key hold: \(rest + lost + more) keys not typed: another app has the keyboard")
        beep()
        return rest
    }

    /// With the lock.
    private func dropKept(_ isDropped: (HeldKey) -> Bool) {
        let all = keptKeys.count
        keptKeys.removeAll(where: isDropped)
        droppedShortcuts += all - keptKeys.count
    }

    /// Posts the events of one held key, marked as ours.
    @MainActor
    private func post(_ events: [CGEvent], gap: TimeInterval) {
        for e in events {
            let mark = OwnEvents.nextMark()
            e.setIntegerValueField(.eventSourceUserData, value: mark)
            lock.withLock {
                guard tap != nil, holding else { return firstPosted = nil } // a late key: no refill
                firstPosted = firstPosted ?? mark
                lastPosted = mark
            }
            LiveSystem.input.post(e, to: nil)
        }
        Thread.sleep(forTimeInterval: gap)
    }

    /// The tap got an event of ours. False: it is one of the refill and would go to another app.
    private func passesOurs(_ event: CGEvent) -> Bool {
        let mark = event.getIntegerValueField(.eventSourceUserData)
        let target = Self.target(of: event)
        let (passes, isLast) = lock.withLock { () -> (Bool, Bool) in
            guard mark != OwnEvents.userData, let firstPosted, mark >= firstPosted else { return (true, false) }
            // For the editor only our own app is the answer: next to it, Pages can be the front app.
            refillTarget = target > 0 && (!refillsEditor || target == getpid()) ? target : nil
            if target > 0, allowedTargets?.contains(target) == false { refillIsLost = true }
            if refillIsLost, event.type == .keyDown { lostKeys += 1 }
            let isLast = mark == lastPosted
            if isLast { lastPosted = nil }
            return (!refillIsLost, isLast)
        }
        if isLast { lastKeyPassed.signal() }
        return passes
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

    public convenience init() { self.init(lock: NSLock()) }

    /// For tests: a lock of their own.
    init(lock: NSLock) { self.lock = lock }

    var isHolding: Bool { lock.withLock { holding } }
    public var waitsForTheNextKey: Bool { lock.withLock { holding && deadKeyPending } }
    public func keepOnlyOurKeys() { lock.withLock { startTarget = getpid() } }
    public var kept: [HeldKey] { lock.withLock { keptKeys } }

    @MainActor
    public func hold(keepAppKeys: Bool) {
        // Held already (Cmd+W while File > Update runs): one more release to wait for. A close
        // keeps our app's keys from now on (#181).
        let nested = lock.withLock { () -> Bool in
            guard holding, depth > 0 else { return false }
            if keepAppKeys { self.keepAppKeys = true }
            depth += 1
            return true
        }
        if nested { return }
        watchFront()
        let layout = KeyLayout.current.data
        // One step for the tap: a key of the user can come at any moment.
        lock.withLock {
            // Held by the tap since the start key (armed): take it over, with its keys.
            if !holding { forgetKept() }
            holding = true
            depth = 1
            startTarget = 0
            self.keepAppKeys = keepAppKeys
            forwarding = false
            self.layout = layout
        }
        let fromClose = keepAppKeys
        Diag.log(.keyhold, .info, "key hold: on (for a close: \(fromClose))")
        // A key typed with Cmd+W can already be on its way to our app when the tap starts: it
        // would be lost there (#181). Keep it like the others.
        if let m = localMonitor { NSEvent.removeMonitor(m) }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let ourWindowIsKey = MainActor.assumeIsolated { NSApp.keyWindow?.isVisible == true }
            return self?.keepLocal(e, ourWindowIsKey: ourWindowIsKey) ?? e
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
        // Keys for another app pass from the Cmd+E press on, before the hot key handler takes
        // the hold (#216).
        watchFront()
        let layout = KeyLayout.current.data
        lock.withLock { // one step for the tap, which can be up
            armed = true
            armedForOurAppOnly = !editorIsKey
            if !holding { self.layout = layout }
        }
        startTap()
        guard startKeyMonitor == nil else { return }
        startKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, let cg = e.cgEvent, self.isStartKey(cg) else { return }
                self.startKeyArrived()
                // After the app handled the press; not inside a loop that this runs (tracking).
                RunLoop.main.perform(inModes: [.default]) { [weak self] in
                    MainActor.assumeIsolated { self?.startKeyWasHandled() }
                }
            }
            return e
        }
    }

    /// Our app got a start key, so it does not hang. A Cmd+W on an empty equation closes the editor and no commit
    /// takes the hold: keys that go to Pages from now on wait behind the held ones.
    @MainActor
    func startKeyArrived() { lock.withLock { startTarget = 0 } }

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

    /// The armed state without the tap (tests).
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
        if OwnEvents.isOurs(event) { return passesOurs(event) ? Unmanaged.passUnretained(event) : nil }
        if isRepeatOfTheStartKey(type, event) { return nil }
        // Armed: the start key goes on to its handler and starts the hold; until then every event
        // passes.
        var isHeld = isHolding
        if type == .keyDown, isStartKey(event) {
            if isForThisHold(event) {
                lock.withLock { startKeyDown = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode)) }
            }
            // Held down: no repeat starts a second commit, now or after the hold.
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0, isForThisHold(event) { return nil }
            let n: Int?
            (n, isHeld) = startAtStartKey(event)
            if let n {
                DispatchQueue.main.async { Diag.log(.keyhold, .info, "key hold: on at the key press") }
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated { self?.endUnclaimed(n, free: 0) }
                }
                return Unmanaged.passUnretained(event)
            }
        }
        if !isHeld { return Unmanaged.passUnretained(event) }
        switch decide(type, event) {
        case .pass: return Unmanaged.passUnretained(event)
        case .drop: return nil
        case .keep:
            if take(event, onlyWhileHeld: true) { return nil }
            // The hold has ended since the look above: the key is not lost, and a start key starts a new one.
            return isHolding ? Unmanaged.passUnretained(event) : handle(type, event)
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

    /// Armed and not held: the hold starts now (the number of this start), else nil. And if it was held.
    private func startAtStartKey(_ event: CGEvent) -> (Int?, isHeld: Bool) {
        let isForThisHold = isForThisHold(event)
        return lock.withLock {
            guard isForThisHold, armed, !holding else { return (nil, holding) }
            forgetKept()
            return (startHold(target: Self.target(of: event)), false)
        }
    }

    /// The hold is on from a start key, and its handler takes it later. With the lock.
    private func startHold(target: pid_t) -> Int {
        startTarget = target
        holding = true
        takesNoMore = false
        depth = 0
        startKeyHolds += 1
        return startKeyHolds
    }

    /// With the lock.
    private func forgetKept() {
        keptKeys = []
        fromOurApp = 0
        deadKeyState = 0
        deadKeyPending = false
        appHasDeadKey = false
        takesNoMore = false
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
            onUnclaimed()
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
        let (frontIsAllowed, allowed, start) = lock.withLock { (frontAllowedNow, allowedTargets, startTarget) }
        if !frontIsAllowed { return .pass }
        let target = Self.target(of: event)
        if target > 0 {
            if let allowed, !allowed.contains(target) { return .pass }
            // Our app has not handled the start key yet (it can hang): the user went from the editor to
            // Pages, or the other way.
            if start > 0, target != start { return .pass }
        }
        // The hot key's key-up always passes: with it dropped, the next Cmd+E did not fire the
        // hot key (seen on screen, #207). A key-up alone types nothing.
        if type == .keyUp, Self.isKey(kVK_ANSI_E, event) { return .pass }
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
        let isAllowed = isAllowedFront(pid)
        lock.withLock { frontAllowedNow = isAllowed }
    }

    @MainActor
    private func isAllowedFront(_ pid: pid_t?) -> Bool {
        allowedFront.map { check in pid.map(check) ?? false } ?? true
    }

    @MainActor
    private func watchFront() {
        let targets = allowedFront.map { check in
            Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier).filter(check) + [getpid()])
        }
        let isAllowed = isAllowedFront(frontmost())
        lock.withLock {
            frontAllowedNow = isAllowed
            allowedTargets = targets
        }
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
        return isKey(kVK_ANSI_E, event) && mods == .maskCommand
    }

    /// The key of `event` gives, with Cmd, the letter that `code` has on a U.S. keyboard: the rule by which the
    /// app registers its hot key and sends its keys (`KeyLayout.commandKey`).
    private static func isKey(_ code: Int, _ event: CGEvent) -> Bool {
        event.getIntegerValueField(.keyboardEventKeycode) == Int64(KeyLayout.lastSeen.commandKey(CGKeyCode(code)))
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

    /// Cmd+S and Cmd+W, for a commit's hold: by the key in the layout in use, or by the character, should the
    /// layout have changed just now. One too many does no harm: its hold ends at once.
    static func isCommitKey(_ event: CGEvent) -> Bool {
        let mods = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        guard mods == .maskCommand else { return false }
        if isKey(kVK_ANSI_S, event) || isKey(kVK_ANSI_W, event) { return true }
        var n = 0
        var c: UniChar = 0
        event.keyboardGetUnicodeString(maxStringLength: 1, actualStringLength: &n, unicodeString: &c)
        return n == 1 && ["s", "w"].contains(String(utf16CodeUnits: [c], count: 1).lowercased())
    }

    /// Keeps one key press of the user's. Cmd and Control shortcuts are dropped at the release,
    /// unless it is to our editor: typed again into Pages after the commit, Cmd+Z would undo our
    /// insert and Cmd+S would save (#113). Text goes
    /// through the layout's dead keys, so Option+E, E comes back as é.
    /// False: not kept, the hold is over (`onlyWhileHeld`).
    @discardableResult
    func take(_ event: CGEvent, onlyWhileHeld: Bool = false) -> Bool {
        let code = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        // Not for the open's hold: a second Cmd+E is superscript.
        let startsACommit = isStartKey(event) && !keepsShortcuts
        return lock.withLock {
            if onlyWhileHeld, !holding || takesNoMore { return false }
            let afterTypedDeadKey = appHasDeadKey
            appHasDeadKey = false
            // Cmd+S again and again: one more Update after this one does it.
            if startsACommit, let last = keptKeys.last, last.isShortcut, last.keyCode == code { return true }
            if !event.flags.intersection([.maskCommand, .maskControl]).isEmpty {
                // Typed again too: it comes after the dead key, which gets no letter.
                if keepsShortcuts {
                    keepDeadKey()
                    appHasDeadKey = false
                }
                keptKeys.append(HeldKey(event, layout: layout))
                return true
            }
            guard let layout else {
                keptKeys.append(HeldKey(event))
                return true
            }
            // As the key itself, not as text: the app has the dead key, and composes.
            if afterTypedDeadKey, HeldKey.ownText(of: event, layout: layout) == nil {
                keptKeys.append(HeldKey(text: nil, keyCode: code, flags: event.flags.rawValue))
                return true
            }
            var state = deadKeyState
            let afterDeadKey = deadKeyPending
            let text = HeldKey.translate(code, flags: event.flags, layout: layout, deadKeys: true, state: &state)
            deadKeyState = state
            deadKeyPending = text == ""
            if deadKeyPending { // wait for the next key
                deadKey = HeldKey(text: nil, keyCode: code, flags: event.flags.rawValue)
                return true
            }
            // An arrow or Return makes no letter: both keys as typed.
            if afterDeadKey, text.map(HeldKey.isPrintable) != true { keptKeys.append(deadKey) }
            var key = HeldKey(event, layout: layout)
            if let text, HeldKey.isPrintable(text),
               afterDeadKey || HeldKey.ownText(of: event, layout: layout) == nil { key.text = text }
            keptKeys.append(key)
            return true
        }
    }

    /// A dead key left at the end is typed again as the key itself: the next key can come after the hold,
    /// and the app composes the two. With the lock.
    private func keepDeadKey() {
        guard deadKeyPending else { return }
        keptKeys.append(deadKey)
        deadKeyState = 0
        deadKeyPending = false
        appHasDeadKey = true
    }

    /// The keyboard layout for the held keys (hold reads the current one).
    func use(layout: Data?) { lock.withLock { self.layout = layout } }

    /// The held state without the tap (tests).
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
            MainActor.assumeIsolated {
                guard frontIsAllowed() else {
                    Diag.log(.keyhold, .notice, "key hold: a late key not typed: another app has the keyboard")
                    return beep()
                }
                if let replay { replay([key]) } else { post(Self.events(for: key), gap: gap) }
            }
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
        let (outer, wasForAClose) = lock.withLock { () -> (Bool, Bool) in
            if depth > 1 {
                depth -= 1
                return (true, false)
            }
            depth = 0
            startTarget = 0
            fromOurApp = 0
            defer { keepAppKeys = false }
            return (false, keepAppKeys)
        }
        if outer { return }
        // A close's hold: keep the monitor a little longer for keys our app gets late (#181).
        if let m = localMonitor {
            if typing, wasForAClose {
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
        // A shortcut of macOS, or a Quit, would come after the user has gone on.
        let isDropped = { [keepsShortcuts] (k: HeldKey) in
            k.isShortcut && (!keepsShortcuts && !toEditor || k.isSystemShortcut(system))
        }
        let failed = typing ? 0 : lock.withLock { () -> Int in
            holding = false
            keepDeadKey()
            dropKept(isDropped)
            defer { keptKeys = [] }
            return keptKeys.count
        }
        let start = now()
        let (typed, questions) = typing ? refill(toEditor: toEditor, isDropped: isDropped) : (0, 0)
        let (dropped, isOver, stopsWatching, stopsTap) = lock.withLock { () -> (Int, Bool, Bool, Bool) in
            defer { droppedShortcuts = 0 }
            counts = (typed, droppedShortcuts)
            return (droppedShortcuts, !holding, !holding && !armed, !holding && !armed && startKeyDown == nil)
        }
        // Armed: the next hold can start at any start key; it follows the front app (#216).
        if stopsWatching { stopWatchingFront() }
        if stopsTap { stopTap() }
        // Counts only: the keys themselves are the user's text.
        if typing {
            Diag.log(.keyhold, .info, "key hold: \(isOver ? "off" : "on for the next commit"), \(typed) keys typed again, \(dropped) shortcuts dropped, "
                + "in \(Int((now() - start) / .milliseconds(1))) ms, asked for the keyboard \(questions) times")
        } else {
            Diag.log(.keyhold, .notice, "key hold: off, \(failed) keys dropped after a failure, \(dropped) shortcuts dropped")
        }
        if failed > 0 || dropped > 0 { beep() }
    }

    /// Text as Unicode strings with no modifiers (exact characters, whatever the modifier
    /// state is now); other keys as the same key and modifiers.
    ///
    /// `layout`: the key goes to our editor, which finds a shortcut by its key (Cmd+T, then N: #537). So a key
    /// that types this text on the layout goes as itself, and has the text too. Not the text of a dead key
    /// with its letter, or of a program: those have no key of their own.
    private static func events(for k: HeldKey, layout: Data? = nil) -> [CGEvent] {
        let src = CGEventSource(stateID: .privateState)
        let flags = CGEventFlags(rawValue: k.flags)
        let isItsKey = k.text == nil || layout.map { HeldKey.translate(k.keyCode, flags: flags, layout: $0) == k.text } == true
        return [true, false].compactMap { isDown in
            let code: CGKeyCode = isItsKey ? k.keyCode : 0
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: isDown)
            if let text = k.text {
                let u = Array(text.utf16)
                e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
            }
            e?.flags = isItsKey ? flags : []
            return e
        }
    }
}

// In an extension, so the class (and its tap callback) does not become main-actor isolated.
extension KeyboardHold: KeyboardHolding {}
