// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing

/// Trait for tests that keep settings in a defaults suite (#269): each suite `testDefaults`
/// makes in the test is a file in a temporary directory of its own, removed when the test
/// ends. A fixed name ("MTRTests.<test>") is in the user's preferences, shared by every
/// process: two test runs at once removed and wrote each other's settings.
struct OwnDefaults: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    /// The directories of the suites made in the running test.
    final class Suites: @unchecked Sendable {
        private let lock = NSLock()
        private var dirs: [URL] = []
        func add(_ dir: URL) { lock.withLock { dirs.append(dir) } }
        func removeAll() {
            for dir in lock.withLock({ dirs }) {
                let suite = OwnDefaults.suite(in: dir)
                UserDefaults().removePersistentDomain(forName: suite)
                CFPreferencesAppSynchronize(suite as CFString)
                try? FileManager.default.removeItem(at: dir)
            }
        }
    }

    @TaskLocal static var current: Suites?

    /// A suite name that is an absolute path keeps its plist there, not in
    /// ~/Library/Preferences.
    static func suite(in dir: URL) -> String { dir.appending(path: "settings").path }

    func provideScope(for test: Test, testCase: Test.Case?,
                      performing function: @Sendable () async throws -> Void) async throws {
        let suites = Suites()
        defer { suites.removeAll() }
        try await Self.$current.withValue(suites) { try await function() }
    }
}

extension Trait where Self == OwnDefaults {
    static var ownDefaults: Self { OwnDefaults() }
}

/// A new, empty defaults suite for this test, removed when it ends (the test needs
/// `.ownDefaults`). Never in the user's preferences, never the app's own domain.
func testDefaults(_ name: String) -> UserDefaults {
    let dir = FileManager.default.temporaryDirectory.appending(path: "MTRTests.\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    if let suites = OwnDefaults.current {
        suites.add(dir)
    } else {
        Issue.record("\(name): add the .ownDefaults trait, or this defaults suite stays")
    }
    return UserDefaults(suiteName: OwnDefaults.suite(in: dir))!
}
