import AppKit
import MathCore

public enum Pages {
    /// From /Applications/Pages Creator Studio.app/Contents/Info.plist.
    public static let bundleID = "com.apple.Pages"

    public static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }
}

/// Inserts an equation inline at the Pages caret:
/// RTFD + PDF on the pasteboard, Cmd+V, Backspace (drops the U+200B), Shift+Left (selects the
/// picture as text), Baseline Shift = -descent through AX (#1), Right (caret after it).
/// Needs Accessibility permission (key events and AX).
///
/// It has the shape of the `EquationHost` seam (docs/phase2-plan.md), which M1 defines in
/// EditorUI with `MathExport.EquationPDF`. Conformance is added in the app target once M1 is
/// merged; until then the debug menu drives it with `TestEquation`.
@MainActor
public final class PagesHost {
    public let app: NSRunningApplication
    public var keys = KeySender()
    public var shifter = BaselineShifter()
    public var activationTimeout: TimeInterval = 2.0
    /// Time for Pages to finish the paste before the next keys.
    public var pasteSettle: TimeInterval = 0.25

    public init(app: NSRunningApplication) { self.app = app }

    public convenience init() throws {
        guard let app = Pages.running else { throw PagesBridgeError.pagesNotRunning }
        self.init(app: app)
    }

    public var returnTitle: String { "Close and Return to Pages" }

    /// Edit again is Phase 3 work (copy the selected picture, read the PDF payload).
    public func load() -> Equation? { nil }

    public func commit(_ pdf: InlinePDF) async throws {
        guard !app.isTerminated else { throw PagesBridgeError.pagesNotRunning }
        guard AXIsProcessTrusted() else { throw PagesBridgeError.noAccessibilityPermission }
        try InlinePasteboard.write(pdf)
        try await activatePages()
        try keys.send(.paste)
        try await Task.sleep(for: .seconds(pasteSettle))
        try keys.send(.backspace)
        try keys.send(.shiftLeft)
        try await Task.sleep(for: .milliseconds(100))
        try shifter.apply(points: -pdf.descent, pid: app.processIdentifier)
        try keys.send(.right)
    }

    /// Activates Pages and waits until it is the front app.
    public func activatePages() async throws {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier { return }
        Activation.yieldAndActivate(app)
        let end = ContinuousClock.now + .seconds(activationTimeout)
        while NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier {
            guard ContinuousClock.now < end else { throw PagesBridgeError.pagesNotFrontmost }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
