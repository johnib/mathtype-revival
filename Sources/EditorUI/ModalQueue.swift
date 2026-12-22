// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// Runs modal alerts and forms from main run loop blocks, one at a time (#415, #417).
///
/// `runModal` called inside a main-queue job (a `Task`, a `DispatchQueue.main.async` block)
/// keeps the main queue busy: no other main-actor job (commits, Cmd+E, the relay retry) and no
/// main-queue block runs until the alert closes. From a run loop block in the common modes, the
/// modal loop drains the main queue. The bodies run in order and never inside each other: a
/// second alert waits until the first one is closed.
@MainActor
public enum ModalQueue {
    private static var waiting: [@MainActor () -> Void] = []
    private static var running = false

    /// Runs `body` (which shows a modal) from a main run loop block, after any earlier one.
    public static func run(_ body: @escaping @MainActor () -> Void) {
        waiting.append(body)
        scheduleNext()
    }

    /// The same, for a body whose result the caller awaits.
    public static func result<T>(_ body: @escaping @MainActor () -> T) async -> T {
        await withCheckedContinuation { (done: CheckedContinuation<T, Never>) in
            run { done.resume(returning: body()) }
        }
    }

    private static func scheduleNext() {
        guard !running, !waiting.isEmpty else { return }
        running = true
        let body = waiting.removeFirst()
        let main = CFRunLoopGetMain()
        CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue) {
            MainActor.assumeIsolated {
                body()
                running = false
                scheduleNext()
            }
        }
        CFRunLoopWakeUp(main)
    }
}
