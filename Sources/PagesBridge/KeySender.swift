// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Carbon.HIToolbox
import CoreGraphics
import EditorUI
import Foundation

/// Sends key presses to the front app. `KeySender` posts real events; tests use a fake.
@MainActor
public protocol KeySending {
    func send(_ key: KeySender.Key) throws
}

/// Types text that no key has, as the U+200B.
@MainActor
public protocol TextSending: KeySending {
    func type(_ text: String) throws
}

/// Posts key presses to the session (the front app gets them). Needs Accessibility
/// permission (`CGPreflightPostEventAccess`).
public struct KeySender: Sendable {
    /// A key, by its place on a U.S. keyboard. With Cmd and with Control that means its letter: Cmd+C goes out as
    /// the key that gives c with Cmd in the layout in use.
    public struct Key: Sendable, Equatable {
        public var code: CGKeyCode
        public var flags: CGEventFlags
        public init(_ code: Int, _ flags: CGEventFlags = []) {
            self.code = CGKeyCode(code)
            self.flags = flags
        }

        public static let paste = Key(kVK_ANSI_V, .maskCommand)
        public static let copy = Key(kVK_ANSI_C, .maskCommand)
        public static let backspace = Key(kVK_Delete)
        public static let shiftLeft = Key(kVK_LeftArrow, .maskShift)
        public static let right = Key(kVK_RightArrow)
        public static let left = Key(kVK_LeftArrow)
        public static let shiftRight = Key(kVK_RightArrow, .maskShift)

        /// The same move in text order (#376). The arrow keys move on the screen: in a
        /// right-to-left paragraph (Hebrew, Arabic) Left goes to the next character, so
        /// Shift+Left selected the text after the picture, not the picture. Control+B and
        /// Control+F (with Shift: extend the selection) are the standard macOS keys for
        /// moveBackward: and moveForward:, which go back and forward in the text whatever its
        /// direction. Other keys are unchanged.
        public var inTextOrder: Key {
            switch self {
            case .left: Key(kVK_ANSI_B, .maskControl)
            case .right: Key(kVK_ANSI_F, .maskControl)
            case .shiftLeft: Key(kVK_ANSI_B, [.maskControl, .maskShift])
            case .shiftRight: Key(kVK_ANSI_F, [.maskControl, .maskShift])
            default: self
            }
        }

        /// How the key goes out on `layout`: its key code, and a string for the event.
        ///
        /// - With Cmd: the key with that letter (#529). Pages finds a menu item by the character that the key gives
        ///   with Cmd. A string of our own would hide the item from it.
        /// - With Control: macOS finds the command by the character of the key without Control, and by its case
        ///   (^f moves, ^F selects). So the key that types it. On a Hebrew layout no key types an f, and Pages did
        ///   nothing (#530): only there the event has a string, which counts more than the layout. After such an
        ///   event the menus of Pages show the new selection about 1 s later (measured, see `forTheMenus`).
        func event(on layout: KeyLayout) -> (code: CGKeyCode, text: String?) {
            if self == .forTheMenus { return (code, nil) }
            if flags.contains(.maskCommand) { return (layout.commandKey(code), nil) }
            let shift = flags.contains(.maskShift)
            guard flags.contains(.maskControl), let text = KeyLayout.us(code, shift: shift) else { return (code, nil) }
            let key = layout.key(thatTypes: text, shift: shift, first: code)
            return (key ?? code, key == nil ? text : nil)
        }

        /// Sent directly after an event with a string of its own: Pages then brings its menus up to date at once
        /// (75 ms), as after any other key; else they are 1 s late (measured). The same for typed text, a paste of a
        /// picture and a Backspace. The 9 of the keypad does nothing with these three on any layout, so also when the
        /// user changes the layout before Pages gets to it. Pages plays the alert sound for a function key (#676).
        static let forTheMenus = Key(kVK_ANSI_Keypad9, [.maskCommand, .maskControl, .maskAlternate])
    }

    /// Pause after each key so the target handles it before the next step. A commit has none: it waits
    /// for what Pages shows (`PagesHost.sendToPages`).
    public var gap: TimeInterval

    /// Post to this app only (`CGEvent.postToPid`), not to the front app: a key can then
    /// never reach another app (#191). Pages handles arrows, Backspace, Cmd+C and Cmd+V posted
    /// this way while it is in front (checked on screen); in the background it ignores its
    /// menu shortcuts, and nothing goes elsewhere. nil: the session, to the front app.
    public var targetPID: pid_t?

    public init(gap: TimeInterval = 0.05, targetPID: pid_t? = nil) {
        self.gap = gap
        self.targetPID = targetPID
    }

    /// The same sender, posting to `pid` only.
    public func posting(to pid: pid_t, gap: TimeInterval? = nil) -> KeySender { KeySender(gap: gap ?? self.gap, targetPID: pid) }

    @MainActor
    public func send(_ key: Key) throws {
        for e in try Self.events(for: key) { LiveSystem.input.post(e, to: targetPID) }
        if key.event(on: .current).text != nil {
            for e in try Self.events(for: .forTheMenus) { LiveSystem.input.post(e, to: targetPID) }
        }
        if gap > 0 { Thread.sleep(forTimeInterval: gap) }
    }

    /// The press and the release of `key`, for the layout in use.
    @MainActor
    static func events(for key: Key) throws -> [CGEvent] {
        let (code, text) = key.event(on: .current)
        return try events(code, key.flags, text)
    }

    @MainActor
    public func type(_ text: String) throws {
        for e in try Self.events(0, [], text) { LiveSystem.input.post(e, to: targetPID) }
        if gap > 0 { Thread.sleep(forTimeInterval: gap) }
    }

    @MainActor
    private static func events(_ code: CGKeyCode, _ flags: CGEventFlags, _ text: String?) throws -> [CGEvent] {
        // Our own state, not the session's: our Shift+arrows must not change the modifier
        // state other apps see (#198).
        let src = CGEventSource(stateID: .privateState)
        // Keys pressed by the user (Cmd from a hot key) must not leak into our events.
        src?.setLocalEventsFilterDuringSuppressionState([.permitLocalMouseEvents, .permitSystemDefinedEvents],
                                                        state: .eventSuppressionStateSuppressionInterval)
        return try [true, false].map { isDown in
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: isDown)
            else { throw PagesBridgeError.eventCreation }
            e.flags = flags
            if let text {
                e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
            }
            // KeyboardHold lets these through while it holds the user's keys (#96).
            e.setIntegerValueField(.eventSourceUserData, value: OwnEvents.userData)
            return e
        }
    }
}

// In an extension, so the struct does not become main-actor isolated.
extension KeySender: TextSending {}
