// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import ApplicationServices
import Diagnostics
@testable import PagesBridge
import Testing

/// The permission for Pages itself (#665).
@Suite struct PagesAccessTests {
    @Test func thePermissionForAnotherAppIsNotThePermissionForPages() {
        #expect(AccessibilityPermission.access(anyApp: true, pages: { false }) == .notForPages)
    }

    @Test func pagesIsAllowed() {
        #expect(AccessibilityPermission.access(anyApp: true, pages: { true }) == .granted)
    }

    /// Before macOS 27.3 there is one switch for all apps.
    @Test func anOlderMacOSHasOneAnswer() {
        #expect(AccessibilityPermission.access(anyApp: true, pages: { nil }) == .granted)
        #expect(AccessibilityPermission.access(anyApp: false, pages: { nil }) == .off)
    }

    @Test func noPermissionAtAll() {
        #expect(AccessibilityPermission.access(anyApp: false, pages: { false }) == .off)
    }
}

/// One failed read says where and why (#665).
@MainActor
@Test func aFailedReadOfTheSelectionSaysWhy() throws {
    let sink = SpanLog()
    let reader = MenuSelectionReader() // the close uses the reader of the open
    for flow in [SpanName.open, .commit] { Flow.$sinkOverride.withValue(sink) {
        let root = Flow.begin(flow)
        // No app has this process ID: the first read already fails.
        Flow.$current.withValue(root) {
            #expect(reader.hasSelection(pid: 99_999_999) == nil)
            #expect(reader.hasSelection(pid: 99_999_999) == nil)
        }
        root.end()
    } }
    guard AXIsProcessTrusted() else { return } // a runner with no permission does not read
    let a = try #require(sink.all.first { $0.name == SpanName.commit.rawValue }?.attributes)
    #expect(a[.selectionReadStage] == .token(MenuReadStage.menuBar))
    #expect(a[.selectionReadFailures] == .int(2), "of this flow only")
    #expect(a[.selectionReadError] != .int(0) && a[.selectionReadError] != nil)
    #expect(a[.selectionReadMaxMs] != nil)
}
