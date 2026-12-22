// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
@testable import EditorUI

/// Suite trait for tests that make editor windows (#86): each test runs with an
/// `OffscreenPresenter`, so nothing goes on the screen, and fails if a window of the test
/// process is visible when it ends.
///
/// Two copies, one per test target: this one and `Tests/PagesBridgeTests/NoVisibleWindows.swift`. They differ only in the
/// EditorUI import. Change both together.
struct NoVisibleWindows: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?,
                      performing function: @Sendable () async throws -> Void) async throws {
        await MainActor.run { NoVisibleWindows.install() }
        // Settings of its own for each editor (`ownSettings`).
        if OwnDefaults.current == nil {
            try await OwnDefaults().provideScope(for: test, testCase: testCase, performing: function)
        } else {
            try await function()
        }
        let visible = await MainActor.run { NoVisibleWindows.visibleWindows() }
        #expect(visible.isEmpty, "windows on the screen after \(test.name): \(visible)")
    }

    /// The presenter the tests share (installed once; tests read what it recorded).
    @MainActor static let presenter = OffscreenPresenter()

    @MainActor static func install() {
        if Presentation.presenter !== presenter { Presentation.presenter = presenter }
    }

    /// Titles of the visible windows of this process.
    @MainActor static func visibleWindows() -> [String] {
        NSApplication.shared.windows.filter(\.isVisible).map { "\(type(of: $0)) \"\($0.title)\"" }
    }
}

extension Trait where Self == NoVisibleWindows {
    static var noVisibleWindows: Self { NoVisibleWindows() }
}
