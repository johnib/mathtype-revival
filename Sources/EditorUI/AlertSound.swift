// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// The alert sound, for a key or a command that does nothing. The app plays it only here: a test run played it more
/// than 200 times (#678).
@MainActor
public enum AlertSound {
    /// The program that runs the tests: `swift test`, or Xcode.
    nonisolated static let isATest = ["swiftpm-testing-helper", "xctest"].contains(ProcessInfo.processInfo.processName)

    public static func play() {
        if !isATest { NSSound.beep() }
    }
}
