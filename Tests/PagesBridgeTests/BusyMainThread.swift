// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

/// Makes this Mac as slow as a CI runner, to find a test that measures real time (#643). Off, unless
/// `MTR_BUSY_MAIN=1` is set:
///
///     MTR_BUSY_MAIN=1 swift test --filter PagesBridgeTests
///
/// From the first test with `.noRealTime` on, the main thread is held for 30 s, as by the tests that make many
/// commits. After that it is held 2 s at a time: each time the other tests get one step, 2 s late.
@MainActor
enum BusyMainThread {
    static let startIfAsked: Void = {
        guard ProcessInfo.processInfo.environment["MTR_BUSY_MAIN"] == "1" else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { hold(30, then: 40) }
    }()

    private static func hold(_ seconds: TimeInterval, then times: Int) {
        Thread.sleep(forTimeInterval: seconds)
        if times > 0 { DispatchQueue.main.async { hold(2, then: times - 1) } }
    }
}
