// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import MathLayout

// #389: the launch font check (STIX Two Math, #294) runs off the main thread with a time
// limit: a font server call that does not come back (#381) must not freeze the launch.

/// Waits on the main actor for `checkAtLaunch`'s result.
@MainActor
private func launchCheck(timeLimit: Double, _ check: @escaping @Sendable () -> String?)
    async -> MathFont.LaunchCheck {
    await withCheckedContinuation { (done: CheckedContinuation<MathFont.LaunchCheck, Never>) in
        MathFont.checkAtLaunch(timeLimit: timeLimit, check: check) { done.resume(returning: $0) }
    }
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func aStuckFontCheckLeavesTheMainThreadFreeAndTheLaunchGoesOn() async {
    let release = DispatchSemaphore(value: 0)
    let ended = Counter()
    let result = await launchCheck(timeLimit: 0.3) {
        _ = release.wait(timeout: .now() + 30) // fontd not answering
        ended.add()
        return nil
    }
    #expect(result == .timedOut)
    #expect(ended.count == 0, "the launch waited for the stuck check")
    release.signal()
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func aFontProblemIsStillReported() async {
    let result = await launchCheck(timeLimit: 30) { "The STIX Two Math font is missing." }
    #expect(result == .problem("The STIX Two Math font is missing."))
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func theSystemFontPassesTheLaunchCheck() async {
    let result = await launchCheck(timeLimit: 30) { MathFont.problem() }
    #expect(result == .ok)
}
