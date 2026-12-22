// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Foundation
@testable import PagesBridge

/// A keyboard for one test: `LiveSystem.$testInput.withValue(FakeInput()) { ... }`. The test sends
/// key events to the taps and sees what was posted. Without it, a test has a keyboard that does
/// nothing.
@MainActor
final class FakeInput: SystemInput {
    final class Tap: EventTap, @unchecked Sendable {
        let handle: Handler
        private(set) var isUp = true
        private(set) var enables = 0
        init(_ handle: @escaping Handler) { self.handle = handle }
        func enable() { enables += 1 }
        func stop() { isUp = false }
        /// False: the tap dropped the event.
        func passes(_ type: CGEventType, _ event: CGEvent) -> Bool { handle(type, event) != nil }
    }

    private(set) var taps: [Tap] = []
    private(set) var posted: [(event: CGEvent, pid: pid_t?)] = []
    /// Gets each posted event, as macOS sends it on. nil: it goes through the taps, and no further.
    var onPost: ((CGEvent) -> Void)?
    private var hotKeys: Set<[UInt32]> = []
    /// The key codes in the order in which the hot key came on them, and went off (negative).
    private(set) var hotKeyLog: [Int] = []
    /// Another app has this hot key.
    var takenHotKey: UInt32?
    var mouseState = MouseState()
    nonisolated func mouse() -> MouseState { MainActor.assumeIsolated { mouseState } }

    /// Each start (true) and stop of a watch of the mouse, in order.
    var mouseWatches: [Bool] = []
    nonisolated func watchMouse() -> (any MouseWatch)? {
        MainActor.assumeIsolated { mouseWatches.append(true) }
        return Watch(self)
    }
    private final class Watch: MouseWatch {
        let input: FakeInput
        init(_ input: FakeInput) { self.input = input }
        func stop() { MainActor.assumeIsolated { input.mouseWatches.append(false) } }
    }

    nonisolated func startTap(_ handle: @escaping EventTap.Handler) -> (any EventTap)? {
        let tap = Tap(handle)
        MainActor.assumeIsolated { taps.append(tap) }
        return tap
    }

    nonisolated func post(_ event: CGEvent, to pid: pid_t?) {
        nonisolated(unsafe) let event = event
        MainActor.assumeIsolated {
            posted.append((event, pid))
            if let onPost { return onPost(event) }
            if pid == nil { _ = taps.reversed().first { $0.isUp && !$0.passes(event.type, event) } }
        }
    }

    /// As macOS: the same keys a second time are refused.
    func registerHotKey(_ keyCode: UInt32, modifiers: UInt32, id: UInt32) throws -> @MainActor () -> Void {
        guard keyCode != takenHotKey, hotKeys.insert([keyCode, modifiers]).inserted else { throw PagesBridgeError.hotKeyRegistration(-9878) }
        hotKeyLog.append(Int(keyCode))
        return {
            self.hotKeys.remove([keyCode, modifiers])
            self.hotKeyLog.append(-Int(keyCode))
        }
    }
}
