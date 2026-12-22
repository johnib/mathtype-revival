// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing

/// Suite trait for tests of the app delegate: from the first one on, no window of this process can come on the
/// screen or get the keyboard. Each way of AppKit to order a window in does nothing.
///
/// `.noVisibleWindows` is not enough for them: it replaces the editor's presenter, and the delegate also uses alerts
/// and sheets.
struct NoWindowOrdering: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        try await MainActor.run {
            Self.block()
            try #require(Self.isBlocked(), "a window can come on the screen: the test does not run")
        }
        try await function()
    }

    /// How many times a window was not ordered in.
    @MainActor private(set) static var count = 0
    @MainActor private static var isDone = false

    @MainActor private static func block() {
        _ = NSApplication.shared
        guard !isDone else { return }
        isDone = true
        for type in [NSWindow.self, NSPanel.self] {
            for name in ["makeKeyAndOrderFront:", "orderFront:", "orderBack:"] {
                let nothing: @convention(block) (AnyObject, AnyObject?) -> Void = { _, _ in MainActor.assumeIsolated { count += 1 } }
                replace(name, of: type, with: nothing)
            }
            let nothing: @convention(block) (AnyObject) -> Void = { _ in MainActor.assumeIsolated { count += 1 } }
            replace("orderFrontRegardless", of: type, with: nothing)
            let noOrder: @convention(block) (AnyObject, Int, Int) -> Void = { _, _, _ in MainActor.assumeIsolated { count += 1 } }
            replace("orderWindow:relativeTo:", of: type, with: noOrder)
        }
    }

    @MainActor private static func replace(_ name: String, of type: AnyClass, with block: Any) {
        let selector = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(type, selector) else { preconditionFailure("no \(name)") }
        class_replaceMethod(type, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method))
    }

    /// Tries each way with a window that nobody could see: clear, 1 x 1, and far off the screen.
    @MainActor private static func isBlocked() -> Bool {
        let place = NSRect(x: -30_000, y: -30_000, width: 1, height: 1)
        return [NSWindow(contentRect: place, styleMask: .borderless, backing: .buffered, defer: false),
                NSPanel(contentRect: place, styleMask: .borderless, backing: .buffered, defer: false)].allSatisfy { w in
            w.isReleasedWhenClosed = false
            w.alphaValue = 0
            let before = count
            w.makeKeyAndOrderFront(nil)
            w.orderFront(nil)
            w.orderBack(nil)
            w.orderFrontRegardless()
            w.order(.above, relativeTo: 0)
            return !w.isVisible && count == before + 5
        }
    }
}

extension Trait where Self == NoWindowOrdering {
    static var noWindowOrdering: Self { NoWindowOrdering() }
}
