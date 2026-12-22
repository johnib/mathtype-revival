// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

/// The time of a wait for Pages: the time in which our app could look.
///
/// A wait looks at Pages, pauses for some ms, and looks again, up to a limit. On a busy Mac the pause
/// can end a second late. With the clock on the wall, a wait of 1 s then gave up after two looks, and
/// the commit stopped with a false message ("another app came to the front", "Pages did not answer")
/// although Pages was fine. So the time that a pause is late does not count, as for the hold that
/// nobody took (#240). The time of the looks counts: a look at a busy Pages waits for Pages.
///
/// A wait looks one more time after its last pause, before it gives up.
struct FreeTime {
    /// More late time than this counts, so a wait always ends.
    static let mostLate: Duration = .seconds(20)
    /// The clock (tests replace it).
    @TaskLocal static var clock: any WaitClock = RealClock()

    private let clock = Self.clock
    private var late: Duration = .zero

    var now: ContinuousClock.Instant { clock.now - late }

    /// On the main actor, so that the end is when our app goes on, not when the pause is over: the main
    /// thread can be busy with something else in between, and that is most of the late time.
    @MainActor
    mutating func pause(_ time: Duration) async throws {
        let start = clock.now
        try await clock.sleep(for: time)
        leaveOut(clock.now - start - time)
    }

    /// The same on the thread itself, for the steps that do not give the main thread back.
    mutating func block(_ time: Duration) {
        let start = clock.now
        clock.block(for: time)
        leaveOut(clock.now - start - time)
    }

    /// A pause with no limit around it.
    @MainActor
    static func sleep(for time: Duration) async throws { try await clock.sleep(for: time) }

    private mutating func leaveOut(_ time: Duration) {
        if time > .zero { late = min(late + time, Self.mostLate) }
    }
}

protocol WaitClock: Sendable {
    var now: ContinuousClock.Instant { get }
    @MainActor
    func sleep(for time: Duration) async throws
    func block(for time: Duration)
    /// Runs `action` after `time`. Nobody waits for it.
    @MainActor
    func after(_ time: Duration, _ action: @escaping @MainActor () -> Void)
}

private struct RealClock: WaitClock {
    var now: ContinuousClock.Instant { .now }
    func sleep(for time: Duration) async throws { try await Task.sleep(for: time) }
    func block(for time: Duration) { Thread.sleep(forTimeInterval: time / .seconds(1)) }
    func after(_ time: Duration, _ action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: time)
            action()
        }
    }
}
