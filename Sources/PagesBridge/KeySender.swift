// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Sends key presses to the front app. `KeySender` posts real events; tests use a fake.
@MainActor
public protocol KeySending {
    func send(_ key: KeySender.Key) throws
}

/// Posts key presses to the session (the front app gets them). Needs Accessibility
/// permission (`CGPreflightPostEventAccess`).
public struct KeySender: Sendable {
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

        /// The arrow key for a text-order move (the inverse of `inTextOrder`).
        public var asArrow: Key {
            for arrow in [Key.left, .right, .shiftLeft, .shiftRight] where arrow.inTextOrder == self { return arrow }
            return self
        }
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

    public func send(_ key: Key) throws {
        // Our own state, not the session's: our Shift+arrows must not change the modifier
        // state other apps see (#198).
        let src = CGEventSource(stateID: .privateState)
        // Keys pressed by the user (Cmd from a hot key) must not leak into our events.
        src?.setLocalEventsFilterDuringSuppressionState([.permitLocalMouseEvents, .permitSystemDefinedEvents],
                                                        state: .eventSuppressionStateSuppressionInterval)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: key.code, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: key.code, keyDown: false)
        else { throw PagesBridgeError.eventCreation }
        down.flags = key.flags
        up.flags = key.flags
        // KeyboardHold lets these through while it holds the user's keys (#96).
        down.setIntegerValueField(.eventSourceUserData, value: OwnEvents.userData)
        up.setIntegerValueField(.eventSourceUserData, value: OwnEvents.userData)
        LiveSystem.input.post(down, to: targetPID)
        LiveSystem.input.post(up, to: targetPID)
        if gap > 0 { Thread.sleep(forTimeInterval: gap) }
    }
}

// In an extension, so the struct does not become main-actor isolated.
extension KeySender: KeySending {}
