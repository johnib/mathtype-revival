import AppKit
import EditorUI
import MathCore
import MathExport

public enum Pages {
    /// From /Applications/Pages Creator Studio.app/Contents/Info.plist.
    public static let bundleID = "com.apple.Pages"

    public static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }
}

/// The editor's host for Pages. Needs Accessibility permission (key events and AX).
///
/// Commit: RTFD + PDF on the pasteboard, Cmd+V, Backspace (drops the U+200B), Shift+Left
/// (selects the picture as text), Baseline Shift = -descent through AX (#1), Right (caret after
/// it), Baseline Shift = 0 at the caret (#31). The user's clipboard is put back afterwards.
///
/// Where the paste goes (`Target`):
/// - `.caret`: a new equation at the caret.
/// - `.selection`: edit again; Pages still has our picture selected as text, so the paste
///   replaces it.
/// - `.object`: edit again; the picture is selected as an object (a click on it). A paste over
///   an object selection does nothing in Pages, so Delete removes it first and leaves the
///   caret in its place.
/// - `.lastInsert`: after a commit (File > Update) the caret is right after our picture;
///   Shift+Left selects it again, so the next commit replaces it.
@MainActor
public final class PagesHost: EquationHost {
    public enum Target: Equatable, Sendable { case caret, selection, object, lastInsert }

    public let app: NSRunningApplication
    public private(set) var target: Target
    /// The equation read from the selected picture (edit again), else nil.
    public let original: Equation?
    public var keys = KeySender()
    public var shifter = BaselineShifter()
    public var activationTimeout: TimeInterval = 2.0
    /// Time for Pages to finish the paste before the next keys.
    public var pasteSettle: TimeInterval = 0.25
    /// Step log (the app writes it to its log).
    public var log: (@MainActor (String) -> Void)?

    public init(app: NSRunningApplication, editing original: Equation? = nil, target: Target? = nil) {
        self.app = app
        self.original = original
        self.target = target ?? (original == nil ? .caret : .selection)
    }

    public convenience init() throws {
        guard let app = Pages.running else { throw PagesBridgeError.pagesNotRunning }
        self.init(app: app)
    }

    public var returnTitle: String { "Close and Return to Pages" }

    public func load() -> Equation? { original }

    public func commit(_ pdf: EquationPDF) async throws {
        guard !app.isTerminated else { throw PagesBridgeError.pagesNotRunning }
        guard AccessibilityPermission.isGranted else { throw PagesBridgeError.noAccessibilityPermission }
        let saved = PasteboardSnapshot()
        defer { saved.restore() }
        EquationClipboard.write(pdf, to: .general)
        try await activatePages()
        switch target {
        case .lastInsert: try keys.send(.shiftLeft)
        case .object: try keys.send(.backspace)
        case .caret, .selection: break
        }
        try keys.send(.paste)
        try await Task.sleep(for: .seconds(pasteSettle))
        try keys.send(.backspace)
        try keys.send(.shiftLeft)
        try await Task.sleep(for: .milliseconds(100))
        do {
            let r = try shifter.apply(points: -pdf.descent, pid: app.processIdentifier)
            log?("baseline shift on the picture: \(r.before) -> \(r.after)")
        } catch {
            // The picture is in; do not leave it selected (the next key would replace it).
            try? keys.send(.right)
            target = .lastInsert
            throw error
        }
        try keys.send(.right)
        target = .lastInsert
        // The caret takes the attributes of the picture before it: set the shift back to 0
        // for the text typed next (#31).
        try await Task.sleep(for: .milliseconds(50))
        let r = try shifter.apply(points: 0, pid: app.processIdentifier)
        log?("baseline shift at the caret: \(r.before) -> \(r.after)")
    }

    /// The editor closed with an empty equation: delete our picture, as MathType deletes an
    /// equation whose window closes empty (#85). `.lastInsert`: Shift+Left selects the picture
    /// that File > Update put in, then Backspace. `.selection` / `.object` (edit again): the
    /// picture is still selected, Backspace. `.caret`: nothing of ours is in Pages.
    public func removeEquation() async throws {
        guard target != .caret else { return }
        guard !app.isTerminated else { throw PagesBridgeError.pagesNotRunning }
        guard AccessibilityPermission.isGranted else { throw PagesBridgeError.noAccessibilityPermission }
        try await activatePages()
        if target == .lastInsert { try keys.send(.shiftLeft) }
        try keys.send(.backspace)
        target = .caret
        log?("empty equation: picture removed")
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

    // MARK: Edit again

    /// Reads the equation selected in Pages (Pages must be in front): Cmd+C, then our PDF
    /// from the pasteboard. Two cases work:
    /// - the picture is selected (a click on it): one Cmd+C;
    /// - nothing is selected and the caret is right after the picture: Shift+Left selects it
    ///   as text, then Cmd+C. If that is not our picture, Right puts the caret back.
    /// Returns a host that replaces the picture, or nil (no equation selected). The selection
    /// is left on the picture. The clipboard is put back.
    public static func editSelection(in app: NSRunningApplication, keys: KeySender = KeySender(),
                                     copyTimeout: TimeInterval = 0.3) async throws -> PagesHost? {
        guard AccessibilityPermission.isGranted else { throw PagesBridgeError.noAccessibilityPermission }
        let pb = NSPasteboard.general
        let saved = PasteboardSnapshot(pb)
        defer { saved.restore(to: pb) }

        func copy() async throws -> Bool {
            let start = pb.changeCount
            try keys.send(.copy)
            let end = ContinuousClock.now + .seconds(copyTimeout)
            while pb.changeCount == start {
                guard ContinuousClock.now < end else { return false }
                try await Task.sleep(for: .milliseconds(20))
            }
            // Pages may write the types in steps; give it a moment.
            try await Task.sleep(for: .milliseconds(50))
            return true
        }

        if try await copy() {
            guard let found = PagesSelection.equationPDF(on: pb) else { return nil }
            return PagesHost(app: app, editing: found.contents.equation,
                             target: found.isObjectSelection ? .object : .selection)
        }
        // No selection: try the character before the caret.
        try keys.send(.shiftLeft)
        if try await copy(), let found = PagesSelection.equationPDF(on: pb) {
            return PagesHost(app: app, editing: found.contents.equation)
        }
        try keys.send(.right)
        return nil
    }
}
