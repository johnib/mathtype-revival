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
///   with Cmd+C: if the selection is not that picture (the user moved the caret), Right
///   puts the caret back and the commit goes in at the caret instead.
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
    /// Tells when Pages has handled the keys before a Baseline Shift step (#114).
    public var selection: any SelectionReading = MenuSelectionReader()
    /// How long to wait for Pages to handle those keys.
    public var keysTimeout: TimeInterval = 2.0
    /// Holds the user's keys while we type into Pages; they go in after (#96).
    public var keyboardHold: any KeyboardHolding = KeyboardHold()
    /// The pasteboard used for the paste (the user's clipboard is put back on it).
    public var pasteboard: NSPasteboard = .general
    public var isTrusted: @MainActor () -> Bool = { AccessibilityPermission.isGranted }
    public var isRunning: @MainActor (NSRunningApplication) -> Bool = { !$0.isTerminated }
    /// Brings Pages to the front before the keys (nil: `activatePages`).
    public var activator: (@MainActor () async throws -> Void)?
    /// The PDF the last commit put in (for `.lastInsert`).
    private var lastInsertPDF: Data?
    /// How long to wait for Pages to answer a Cmd+C.
    public var copyTimeout: TimeInterval = 1.0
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
        // Keys typed during the commit go in after it, at the caret after the picture (#96).
        // Released after the clipboard is back, so a held Cmd+V pastes the user's clipboard.
        keyboardHold.hold()
        defer { keyboardHold.release() }
        let pb = pasteboard
        let saved = PasteboardSnapshot(pb)
        defer { saved.restore(to: pb) }
        try await bringPagesToFront()
        try await selectTarget()
        EquationClipboard.write(pdf, to: pb)
        try keys.send(.paste)
        try await Task.sleep(for: .seconds(pasteSettle))
        try keys.send(.backspace)
        // A caret: the paste and Backspace are done (so the selection seen next is the
        // picture's, not the one the paste replaced).
        _ = try await waitForSelection(false)
        try keys.send(.shiftLeft)
        try await Task.sleep(for: .milliseconds(100))
        do {
            // The shift must go on the picture, not on the caret before Shift+Left is handled.
            guard try await waitForSelection(true) != false else {
                throw PagesBridgeError.axTimeout("Pages to select the picture (Shift+Left)")
            }
            let r = try shifter.apply(points: -pdf.descent, pid: app.processIdentifier)
            log?("baseline shift on the picture: \(r.before) -> \(r.after)")
        } catch {
            // The picture is in; do not leave it selected (the next key would replace it).
            try? keys.send(.right)
            target = .lastInsert
            lastInsertPDF = pdf.data
            throw PagesBridgeError.insertedButNotFinished("its baseline could not be set (\(error))")
        }
        try keys.send(.right)
        target = .lastInsert
        lastInsertPDF = pdf.data
        // The caret takes the attributes of the picture before it: set the shift back to 0
        // for the text typed next (#31).
        try await Task.sleep(for: .milliseconds(50))
        do {
            // Only at a caret: before Pages handles Right, the picture is still selected and
            // the reset would take its shift away (#114).
            guard try await waitForSelection(false) != false else {
                throw PagesBridgeError.axTimeout("Pages to put the caret after the picture (Right)")
            }
            let r = try shifter.apply(points: 0, pid: app.processIdentifier)
            log?("baseline shift at the caret: \(r.before) -> \(r.after)")
        } catch {
            throw PagesBridgeError.insertedButNotFinished(
                "the baseline after it could not be reset; text typed next may sit too low (\(error))")
        }
    }

    /// Waits until Pages has a selection (`want` true) or a caret (false): the keys sent
    /// before are handled. nil when the state cannot be read (the step goes on as before),
    /// false on timeout.
    func waitForSelection(_ want: Bool) async throws -> Bool? {
        let pid = app.processIdentifier
        let end = ContinuousClock.now + .seconds(keysTimeout)
        while true {
            guard let now = selection.hasSelection(pid: pid) else { return nil }
            if now == want { return true }
            guard ContinuousClock.now < end else {
                log?("Pages did not handle the keys in time (selection: \(now), expected \(want))")
                return false
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// The editor closed with an empty equation: delete our picture, as MathType deletes an
    /// equation whose window closes empty (#85). `selectTarget` finds it: after File > Update
    /// (`.lastInsert`) Shift+Left and a Cmd+C check, then Backspace; edit again: Backspace on
    /// the selected picture. If the caret moved since Update, or there is no picture of ours
    /// (`.caret`), nothing is deleted.
    public func removeEquation() async throws {
        guard target != .caret else { return }
        guard isRunning(app) else { throw PagesBridgeError.pagesNotRunning }
        guard isTrusted() else { throw PagesBridgeError.noAccessibilityPermission }
        keyboardHold.hold()
        defer { keyboardHold.release() }
        let pb = pasteboard
        let saved = PasteboardSnapshot(pb)
        defer { saved.restore(to: pb) }
        try await bringPagesToFront()
        let deleted = try await selectTarget() // .object: deleted here
        if target == .selection {
            // Right, then Backspace from the caret after the picture: Backspace on the
            // selection made Pages' smart delete take the space before it too (#109).
            try keys.send(.right)
            try keys.send(.backspace)
            target = .caret
        } else if !deleted {
            log?("empty equation: our picture is not at the caret, nothing removed")
            return
        }
        lastInsertPDF = nil
        log?("empty equation: picture removed")
    }

    /// Selects (`.lastInsert`) or deletes (`.object`) the old picture, then sets `target` to
    /// what is left: the picture selected as text, or a caret in its place. So a commit or a
    /// native insert that fails after this does not send the key again into the user's text
    /// (#76).
    ///
    /// `.lastInsert`: Shift+Left, then Cmd+C must give the picture the last commit put in.
    /// If not (the user clicked elsewhere in Pages, #79), Right puts the caret back and the
    /// commit goes in at the caret. Uses `pasteboard`; the caller restores it.
    ///
    /// `.object`: Cmd+C must give the clicked picture (our equation, as an object) before
    /// Backspace (#97). With no selection the commit goes in at the caret; with another
    /// selection nothing is sent and `selectionChanged` is thrown (the next commit goes in at
    /// the caret).
    /// Returns true when the old picture was deleted here (`.object`).
    @discardableResult
    func selectTarget() async throws -> Bool {
        switch target {
        case .lastInsert:
            try keys.send(.shiftLeft)
            target = .selection
            let copied = try await Self.copySelection(keys: keys, pasteboard: pasteboard, timeout: copyTimeout)
            guard copied, let last = lastInsertPDF.flatMap(PDFReader.read)?.equation,
                  PagesSelection.equationPDF(on: pasteboard)?.contents.equation == last else {
                log?("the caret moved since the last commit: insert at the caret")
                try keys.send(.right)
                target = .caret
                return false
            }
        case .object:
            // Cmd+C first: Backspace must only delete our clicked picture (#97).
            let copied = try await Self.copySelection(keys: keys, pasteboard: pasteboard, timeout: copyTimeout)
            target = .caret
            guard copied else {
                log?("the picture is no longer selected (a caret): insert at the caret")
                return false
            }
            guard let found = PagesSelection.equationPDF(on: pasteboard), found.isObjectSelection,
                  found.contents.equation == original else {
                log?("the selection in Pages changed: nothing deleted")
                throw PagesBridgeError.selectionChanged
            }
            try keys.send(.backspace)
            return true
        case .caret, .selection: break
        }
        return false
    }

    /// Cmd+C; true when Pages wrote the pasteboard within `timeout`.
    static func copySelection(keys: any KeySending, pasteboard pb: NSPasteboard,
                              timeout: TimeInterval) async throws -> Bool {
        let start = pb.changeCount
        try keys.send(.copy)
        let end = ContinuousClock.now + .seconds(timeout)
        while pb.changeCount == start {
            guard ContinuousClock.now < end else { return false }
            try await Task.sleep(for: .milliseconds(20))
        }
        // Pages may write the types in steps; give it a moment.
        try await Task.sleep(for: .milliseconds(50))
        return true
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
                                     isTrusted: Bool = AccessibilityPermission.isGranted,
                                     copyTimeout: TimeInterval = 0.3) async throws -> PagesHost? {
        guard isTrusted else { throw PagesBridgeError.noAccessibilityPermission }
        let saved = PasteboardSnapshot(pb)
        defer { saved.restore(to: pb) }

        func copy() async throws -> Bool {
            try await copySelection(keys: keys, pasteboard: pb, timeout: copyTimeout)
        }

        if try await copy() {
            guard let found = PagesSelection.equationPDF(on: pb) else { return nil }
            if !found.isObjectSelection, hasMoreThanThePicture(pb) { throw PagesBridgeError.selectionNotOnlyEquation }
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

    /// The text Pages copied has more than our one picture: other text or a second picture.
    /// The rich text (flat RTFD) has U+FFFC for each picture; the plain text is not reliable
    /// (Pages writes a picture as a space, and drops it at the ends of a selection).
    static func hasMoreThanThePicture(_ pb: NSPasteboard) -> Bool {
        let rich = [flatRTFD, .rtfd].lazy.compactMap { pb.data(forType: $0) }
            .compactMap { NSAttributedString(rtfd: $0, documentAttributes: nil) }.first
        guard let s = rich?.string ?? pb.string(forType: .string) else { return false }
        let rest = s.unicodeScalars.filter { $0 != "\u{200B}" }
        if rich != nil { return rest.count > 1 || (rest.count == 1 && rest.first != "\u{FFFC}") }
        return rest.count > 1
    }

    static let flatRTFD = NSPasteboard.PasteboardType("com.apple.flat-rtfd")
}
