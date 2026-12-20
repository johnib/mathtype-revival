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
///   Shift+Left selects it again, so the next commit replaces it. The caret is checked first
///   (AX): if the user moved it, the next commit goes in at the new caret instead.
///
/// After the key that selects or deletes the old picture, `target` says what is left in Pages
/// (`.selection` or `.caret`), so a failed step after it does not send that key again (#76).
@MainActor
public final class PagesHost: EquationHost {
    public enum Target: Equatable, Sendable { case caret, selection, object, lastInsert }

    public let app: NSRunningApplication
    public private(set) var target: Target
    /// The equation read from the selected picture (edit again), else nil.
    public let original: Equation?
    public var keys: any KeySending = KeySender()
    public var shifter: any BaselineShifting = BaselineShifter()
    public var caretReader: any CaretReading = AXCaretReader()
    /// The pasteboard used for the paste (the user's clipboard is put back on it).
    public var pasteboard: NSPasteboard = .general
    public var isTrusted: @MainActor () -> Bool = { AccessibilityPermission.isGranted }
    public var isRunning: @MainActor (NSRunningApplication) -> Bool = { !$0.isTerminated }
    /// Brings Pages to the front before the keys (nil: `activatePages`).
    public var activator: (@MainActor () async throws -> Void)?
    /// The caret right after the last commit (for `.lastInsert`).
    public private(set) var lastInsertCaret: Caret?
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
        guard isRunning(app) else { throw PagesBridgeError.pagesNotRunning }
        guard isTrusted() else { throw PagesBridgeError.noAccessibilityPermission }
        let pb = pasteboard
        let saved = PasteboardSnapshot(pb)
        defer { saved.restore(to: pb) }
        EquationClipboard.write(pdf, to: pb)
        try await bringPagesToFront()
        try selectTarget()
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
            lastInsertCaret = caretReader.caret(pid: app.processIdentifier)
            throw error
        }
        try keys.send(.right)
        target = .lastInsert
        // The caret takes the attributes of the picture before it: set the shift back to 0
        // for the text typed next (#31).
        try await Task.sleep(for: .milliseconds(50))
        lastInsertCaret = caretReader.caret(pid: app.processIdentifier)
        log?("caret after the picture: \(lastInsertCaret.map { "\($0)" } ?? "unknown")")
        let r = try shifter.apply(points: 0, pid: app.processIdentifier)
        log?("baseline shift at the caret: \(r.before) -> \(r.after)")
    }

    /// Selects (`.lastInsert`) or deletes (`.object`) the old picture, then sets `target` to
    /// what is left: the picture selected as text, or a caret in its place. So a commit or a
    /// native insert that fails after this does not send the key again into the user's text
    /// (#76).
    func selectTarget() throws {
        switch target {
        case .lastInsert:
            guard caretIsAfterLastInsert() else {
                log?("the caret moved since the last commit: insert at the caret")
                target = .caret
                return
            }
            try keys.send(.shiftLeft)
            target = .selection
        case .object:
            try keys.send(.backspace)
            target = .caret
        case .caret, .selection: break
        }
    }

    /// The caret is still where the last commit left it, right after our picture. Unknown
    /// counts as moved: a paste at the caret never deletes the user's text.
    func caretIsAfterLastInsert() -> Bool {
        guard let then = lastInsertCaret, let now = caretReader.caret(pid: app.processIdentifier) else { return false }
        return now.length == 0 && now.location == then.location && now.afterPicture != false
    }

    func bringPagesToFront() async throws {
        if let activator { try await activator() } else { try await activatePages() }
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
    ///
    /// A text selection with more than our picture in it (text, or a second picture) throws
    /// `selectionNotOnlyEquation`: the commit would paste over all of it and delete the text.
    public static func editSelection(in app: NSRunningApplication, keys: any KeySending = KeySender(),
                                     pasteboard pb: NSPasteboard = .general,
                                     caretReader: any CaretReading = AXCaretReader(),
                                     isTrusted: Bool = AccessibilityPermission.isGranted,
                                     copyTimeout: TimeInterval = 0.3) async throws -> PagesHost? {
        guard isTrusted else { throw PagesBridgeError.noAccessibilityPermission }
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
            if !found.isObjectSelection {
                let selected = caretReader.caret(pid: app.processIdentifier)?.length ?? 1
                if selected > 1 || hasMoreThanThePicture(pb) { throw PagesBridgeError.selectionNotOnlyEquation }
            }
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

    /// The plain text Pages copied has more than one picture character (U+FFFC): other text
    /// or a second picture. The U+200B after our picture does not count.
    static func hasMoreThanThePicture(_ pb: NSPasteboard) -> Bool {
        guard let s = pb.string(forType: .string) else { return false }
        let rest = s.unicodeScalars.filter { $0 != "\u{200B}" }
        return rest.count > 1 || (rest.count == 1 && rest.first != "\u{FFFC}")
    }
}
