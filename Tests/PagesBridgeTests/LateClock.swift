// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import PagesBridge

/// A clock with no real time. Its time goes on only in the pauses that the app makes: to the end of the pause
/// that ends first. So a test gives the same result on a slow Mac, and when other tests hold the main thread.
///
/// Each pause ends late, and `onPause` is what happens in it. The pause itself is in time: it is the main thread
/// that is busy then, and gets to our app after that.
///
/// What a test lets happen later goes on the same clock: `FreeTime.clock.after`, not `Task.sleep`.
final class LateClock: WaitClock, @unchecked Sendable {
    private let lock = NSLock()
    private let start = ContinuousClock.now
    private(set) var passed: Duration = .zero
    private(set) var pauses = 0
    private let late: Duration
    private let onPause: @MainActor (Int) -> Void
    @MainActor private var waits: [(end: Duration, goOn: () -> Void)] = []
    @MainActor private var timers: [(end: Duration, action: @MainActor () -> Void)] = []
    @MainActor private var isGoing = false
    @MainActor private var isOver = false

    init(late: Duration = .milliseconds(900), onPause: @escaping @MainActor (Int) -> Void = { _ in }) {
        self.late = late
        self.onPause = onPause
        NoRealTime.clocks?.add(self)
    }

    var now: ContinuousClock.Instant { lock.withLock { start + passed } }

    private func goOn(to end: Duration) -> Int {
        lock.withLock {
            passed = max(passed, end)
            pauses += 1
            return pauses
        }
    }

    func block(for time: Duration) { _ = goOn(to: passed + time + late) }

    func after(_ time: Duration, _ action: @escaping @MainActor () -> Void) {
        if !isOver { timers.append((passed + time, action)) }
    }

    func sleep(for time: Duration) async throws {
        try Task.checkCancellation()
        if isOver { return try await Task.sleep(for: time) }
        await withCheckedContinuation { done in
            waits.append((passed + time, { done.resume() }))
            endTheNextWait()
        }
        try Task.checkCancellation()
    }

    /// One at a time, and each in a turn of its own: what waited goes on first, and can wait again.
    @MainActor
    private func endTheNextWait() {
        guard !isGoing, let first = waits.indices.min(by: { waits[$0].end < waits[$1].end }) else { return }
        isGoing = true
        let wait = waits.remove(at: first)
        DispatchQueue.main.async { [self] in
            while let next = timers.indices.min(by: { timers[$0].end < timers[$1].end }), timers[next].end <= wait.end {
                let timer = timers.remove(at: next)
                lock.withLock { passed = max(passed, timer.end) }
                FreeTime.$clock.withValue(self) { timer.action() }
            }
            onPause(goOn(to: wait.end))
            lock.withLock { passed += late }
            wait.goOn()
            DispatchQueue.main.async { [self] in
                isGoing = false
                endTheNextWait()
            }
        }
    }

    /// The test is over, but a wait of the app can go on, such as the one for a Pages that never answers. From now
    /// on it takes real time, so that it does not keep the main thread from the other tests.
    @MainActor
    fileprivate func end() {
        isOver = true
        timers = []
    }
}

/// Trait: the waits of the app take no real time, in each test of the suite. A test can still use a `LateClock` of
/// its own.
struct NoRealTime: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    /// The clocks of the running test.
    fileprivate final class Clocks: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [LateClock] = []
        func add(_ clock: LateClock) { lock.withLock { all.append(clock) } }
        @MainActor func end() { lock.withLock { all }.forEach { $0.end() } }
    }
    @TaskLocal fileprivate static var clocks: Clocks?

    /// For the fake Pages: a test with it needs the trait.
    static func check() {
        if !(FreeTime.clock is LateClock) { Issue.record("this test waits in real time: add the trait .noRealTime") }
    }

    func provideScope(for test: Test, testCase: Test.Case?,
                      performing function: @Sendable () async throws -> Void) async throws {
        await MainActor.run { BusyMainThread.startIfAsked }
        let clocks = Clocks()
        let result: Result<Void, any Error>
        do {
            try await Self.$clocks.withValue(clocks) {
                try await FreeTime.$clock.withValue(LateClock(late: .zero)) { try await function() }
            }
            result = .success(())
        } catch { result = .failure(error) }
        await clocks.end()
        try result.get()
    }
}

extension Trait where Self == NoRealTime {
    static var noRealTime: Self { NoRealTime() }
}
