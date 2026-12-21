import Foundation
import Testing
@testable import MathLayout

// #389: the launch font check (STIX Two Math, #294) runs off the main thread with a time
// limit: a font server call that does not come back (#381) must not freeze the launch.

/// Waits on the main actor for `checkAtLaunch`'s result. `heldMain`: how long the call held
/// the main thread before it returned.
@MainActor
private func launchCheck(timeLimit: Double, _ check: @escaping @Sendable () -> String?)
    async -> (result: MathFont.LaunchCheck, heldMain: Duration) {
    var held = Duration.zero
    let result = await withCheckedContinuation { (done: CheckedContinuation<MathFont.LaunchCheck, Never>) in
        let start = ContinuousClock.now
        MathFont.checkAtLaunch(timeLimit: timeLimit, check: check) { done.resume(returning: $0) }
        held = ContinuousClock.now - start
    }
    return (result, held)
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func aStuckFontCheckLeavesTheMainThreadFreeAndTheLaunchGoesOn() async {
    let release = DispatchSemaphore(value: 0)
    let start = ContinuousClock.now
    let (result, heldMain) = await launchCheck(timeLimit: 0.3) {
        _ = release.wait(timeout: .now() + 10) // fontd not answering
        return nil
    }
    let took = ContinuousClock.now - start
    release.signal()
    #expect(result == .timedOut)
    #expect(heldMain < .seconds(1), "the check held the main thread for \(heldMain)")
    #expect(took < .seconds(5), "the launch waited \(took)")
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func aFontProblemIsStillReported() async {
    let (result, _) = await launchCheck(timeLimit: 3) { "The STIX Two Math font is missing." }
    #expect(result == .problem("The STIX Two Math font is missing."))
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func theSystemFontPassesTheLaunchCheck() async {
    let (result, _) = await launchCheck(timeLimit: 10) { MathFont.problem() }
    #expect(result == .ok)
}
