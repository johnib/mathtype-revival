// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import ApplicationServices
import Carbon.HIToolbox
import EditorUI
import MathCore
import MathExport
import Diagnostics

/// The fallback (docs/spec.md): put the equation into Pages as a native Pages equation.
/// Opens Insert > Equation (Cmd+Option+E), puts the LaTeX in its text box and presses Insert,
/// all through key events and the Accessibility API.
///
/// Element lookup uses English titles ("Insert", "Equation…"), like `BaselineShifter`.
/// Inserts LaTeX as a native equation at the Pages caret. Tests use a fake.
@MainActor
public protocol NativeEquationDialog {
    func insert(latex: String, pid: pid_t) async throws
    /// Closes the dialog if it is still open (after a failed insert).
    func cancel(pid: pid_t)
}

@MainActor
public struct PagesEquationDialog: NativeEquationDialog {
    public static let menuTitle = "Insert as Pages Equation (LaTeX)"
    public static let insertButtonTitle = "Insert"
    public static let insertMenuTitle = "Insert"
    public static let equationMenuTitle = "Equation\u{2026}"
    public static let openKey = KeySender.Key(kVK_ANSI_E, [.maskCommand, .maskAlternate])

    public var keys: any KeySending = KeySender()
    /// Pages (`pid`) is the front app (tests replace it). Each key goes only while it is:
    /// with another app in front the key would go there (#196).
    public var isFront: @MainActor (pid_t) -> Bool = { KeyboardFocus.pid() == $0 }
    public var timeout: TimeInterval = 3.0
    /// The pasteboard for the paste, borrowed by the caller.
    var pasteboard = UserClipboard.pasteboard
    /// Pages (`pid`) still runs, and answers Accessibility now (tests replace them).
    var isRunning: @MainActor (pid_t) -> Bool = { NSRunningApplication(processIdentifier: $0)?.isTerminated == false }
    var answers: @MainActor (pid_t) async -> Bool = { await AXElement.appAnswers($0) }

    public init() {}

    /// Pages must be in front with a text caret (or selection) in a document.
    public func insert(latex: String, pid: pid_t) async throws {
        guard isFront(pid) else { throw PagesBridgeError.pagesLostFront(pasted: false) }
        guard AccessibilityPermission.isGranted else { throw PagesBridgeError.noAccessibilityPermission }
        let app = AXElement.application(pid: pid, messagingTimeout: Float(timeout))
        // Each dialog step is a child span of the native insert (#321).
        let dialog = try await Flow.child(.nativeOpenDialog) { () -> (text: AXElement, insert: AXElement?) in
            try send(Self.openKey, to: pid)
            var dialog = try? await wait(.equationDialog, timeout: timeout) { Self.findDialog(in: app) }
            if dialog == nil {
                // The shortcut can be changed by the user: use the menu.
                Diag.log(.native, .info, "Cmd+Option+E did not open the dialog; trying Insert > Equation…")
                try Self.pressMenu(app)
                dialog = try await wait(.equationDialog, timeout: timeout) { Self.findDialog(in: app) }
            }
            guard let dialog else { throw PagesBridgeError.axElementNotFound(.insertEquationDialog) }
            return (dialog.text, dialog.insert)
        }
        try await Flow.child(.nativeFillText) { try await fill(TextBox(dialog.text), with: latex, pid: pid) }
        try await Flow.child(.nativePressInsert) {
            // Pages renders the preview and enables Insert once the LaTeX parses.
            let insert = try await wait(.insertButtonEnabled, timeout: timeout) { () -> AXElement? in
                let b = Self.findDialog(in: app)?.insert
                return (b?.value(kAXEnabledAttribute) as? Bool) == true ? b : nil
            }
            try await Self.pressInsert(press: { try insert.perform(.press, .insertButton) },
                                       dialogClosed: { seconds in
                (try? await wait(.equationDialogClose, timeout: seconds) { Self.findDialog(in: app) == nil ? true : nil }) != nil
            }, timeout: timeout)
        }
        // Never the LaTeX itself: the log is for the steps, not the user's content (#189).
        Diag.log(.native, .notice, "native equation inserted: \(latex.count) characters of LaTeX")
    }

    /// The wait for the dialog to close after Pages gave no answer to the Insert press: it is
    /// busy then, and the close can take longer than `timeout` (#251).
    static let closeTimeoutAfterNoAnswer: TimeInterval = 10

    /// Presses Insert; the dialog closing says the equation went in. Pages can do the press and
    /// still answer kAXErrorCannotComplete (-25204, seen on screen 3 of 3 times): then the
    /// dialog decides too, else the equation went in and the app said it did not (#245). After
    /// no answer the wait is longer, and a dialog still open is a result not known (Pages may
    /// still do the Insert), not "could not be put" (#251).
    static func pressInsert(press: () throws -> Void, dialogClosed: (TimeInterval) async -> Bool,
                            timeout: TimeInterval) async throws {
        var answered = true
        do {
            try press()
        } catch PagesBridgeError.axCall(_, _, .cannotComplete) {
            answered = false // no answer in time; the press may still have been done
        }
        guard await dialogClosed(answered ? timeout : max(timeout, closeTimeoutAfterNoAnswer)) else {
            if !answered { throw PagesBridgeError.insertNotConfirmed }
            throw PagesBridgeError.axElementNotFound(.closedEquationDialog)
        }
    }

    public static let cancelButtonTitle = "Cancel"

    /// Presses the open dialog's Cancel button, else AXCancel on its sheet (#98). Nothing
    /// when no dialog is open.
    public func cancel(pid: pid_t) {
        let app = AXElement.application(pid: pid, messagingTimeout: Float(timeout))
        guard let sheet = Self.findSheet(in: app) else { return }
        if let b = sheet.find(maxDepth: 2, {
            $0.role == kAXButtonRole && $0.string(kAXTitleAttribute) == Self.cancelButtonTitle
        }), (try? b.perform(.press, .cancelButton)) != nil {
            Diag.log(.native, .notice, "equation dialog cancelled")
            return
        }
        try? sheet.perform(.cancel, .equationDialog)
    }

    /// Sends `key` only while Pages is in front; else stops (nothing goes into another app).
    private func send(_ key: KeySender.Key, to pid: pid_t) throws {
        guard isFront(pid) else {
            Diag.log(.native, .error, "Pages is no longer in front: stop")
            throw PagesBridgeError.pagesLostFront(pasted: false)
        }
        if let k = keys as? KeySender { try k.posting(to: pid).send(key) } else { try keys.send(key) }
    }

    /// The dialog's text box (tests replace it).
    struct TextBox {
        enum Reading: Equatable {
            case text(String)
            /// The dialog is closed.
            case gone
            /// Pages is busy.
            case noAnswer
        }
        var set: @MainActor (String) -> Void
        var read: @MainActor () -> Reading

        init(set: @escaping @MainActor (String) -> Void, read: @escaping @MainActor () -> Reading) {
            self.set = set
            self.read = read
        }

        init(_ text: AXElement) {
            set = {
                try? text.set(.focused, kCFBooleanTrue, .equationTextFocus)
                try? text.set(.value, $0 as CFString, .equationText)
            }
            read = {
                var v: AnyObject?
                switch AXUIElementCopyAttributeValue(text.ref, kAXValueAttribute as CFString, &v) {
                case .success: return .text(v as? String ?? "")
                case .noValue: return .text("")
                case .invalidUIElement: return .gone
                default: return .noAnswer
                }
            }
        }
    }

    /// Puts the LaTeX in the text box: the AX value first; if Pages does not take it, a paste.
    /// The caller has borrowed the clipboard for it (`ClipboardLoan`) and gives it back: a Cmd+V
    /// that Pages handles late pastes what is on the clipboard then.
    func fill(_ box: TextBox, with latex: String, pid: pid_t) async throws {
        box.set(latex)
        try await FreeTime.sleep(for: .milliseconds(150))
        // Pages answers in order: with an answer it is done with the value we set, and from here
        // only our paste changes the text. With no answer nothing is pasted.
        let before = try await wait(.equationText, timeout: timeout) { await text(in: box, pid: pid) }
        if before == latex { return }
        Diag.log(.native, .info, "AX value not taken; pasting the LaTeX")
        let clipboard = ClipboardLoan.on(pasteboard)
        ClipboardMarks.write([(.string, Data(latex.utf8))], to: pasteboard, temporary: true)
        clipboard.wroteEquation()
        try send(KeySender.Key(kVK_ANSI_A, .maskCommand), to: pid)
        // With the dialog closed by the user, the Cmd+A was for the document: no paste over it.
        guard case .text = box.read() else { throw PagesBridgeError.axElementNotFound(.equationText) }
        try send(.paste, to: pid)
        clipboard.sent(.paste, to: .init(isRunning: { [isRunning] in isRunning(pid) },
                                         answers: { [answers] in await answers(pid) },
                                         pasted: {
            switch box.read() {
            case .text(let now): now != before
            case .gone: true // closed by the user, after our keys
            case .noAnswer: false
            }
        }))
        let pasted = try? await wait(.equationText, timeout: timeout) { await clipboard.lookForThePaste() ? true : nil }
        if pasted == nil { Diag.log(.native, .error, "Pages did not handle the paste into its equation dialog in time") }
        let now = await text(in: box, pid: pid)
        guard now == latex else {
            // Lengths only: the error goes to the public log (#206).
            throw PagesBridgeError.equationTextNotTaken(expectedLength: latex.count, actualLength: now?.count ?? 0)
        }
    }

    /// The text in the box; nil while Pages is busy or when the dialog is closed.
    private func text(in box: TextBox, pid: pid_t) async -> String? {
        guard await answers(pid), case .text(let s) = box.read() else { return nil }
        return s
    }

    /// The dialog ("Edit Equation"): a sheet on a document window with an "Insert" button and
    /// a text area. Only sheets and popovers are searched: the document window itself has
    /// other text fields (the inspector's font size) that must not get the LaTeX (#60).
    static func findDialog(in app: AXElement) -> (insert: AXElement, text: AXElement)? {
        guard let root = findSheet(in: app), let insert = insertButton(in: root),
              let text = root.find(maxDepth: 6, { $0.role == kAXTextAreaRole }) else { return nil }
        return (insert, text)
    }

    /// The sheet or popover of the dialog: the one with an Insert button and a text area.
    static func findSheet(in app: AXElement) -> AXElement? {
        let windows = (app.value(kAXWindowsAttribute) as? [AXUIElement] ?? []).map(AXElement.init)
        for w in windows {
            for root in w.children where root.role == kAXSheetRole || root.role == "AXPopover" {
                if insertButton(in: root) != nil, root.find(maxDepth: 6, { $0.role == kAXTextAreaRole }) != nil {
                    return root
                }
            }
        }
        return nil
    }

    static func insertButton(in root: AXElement) -> AXElement? {
        root.find(maxDepth: 2, { $0.role == kAXButtonRole && $0.string(kAXTitleAttribute) == insertButtonTitle })
    }

    static func pressMenu(_ app: AXElement) throws {
        guard let bar = app.element(kAXMenuBarAttribute),
              let menu = bar.children.first(where: { $0.string(kAXTitleAttribute) == insertMenuTitle }),
              let item = menu.find(maxDepth: 3, {
                  $0.role == kAXMenuItemRole && $0.string(kAXTitleAttribute) == equationMenuTitle
              })
        else { throw PagesBridgeError.axElementNotFound(.insertEquationMenu) }
        try item.perform(.press, .insertEquationMenu)
    }

    @discardableResult
    private func wait<T>(_ step: AXStep, timeout: TimeInterval, _ f: @MainActor () async -> T?) async throws -> T {
        var time = FreeTime()
        let end = time.now + .seconds(timeout)
        while true {
            if let v = await f() { return v }
            guard time.now < end else { throw PagesBridgeError.axTimeout(step) }
            try await time.pause(.milliseconds(50))
        }
    }
}

extension PagesHost {
    /// The fallback: the equation as a native Pages equation, in the place where `commit`
    /// would put the picture (the selected picture of edit again is replaced).
    /// The key that selects or deletes the old picture updates `target` (#76), so after a
    /// failed dialog step the next commit does not send it again.
    public func insertNativeEquation(_ equation: Equation,
                                     dialog: any NativeEquationDialog = PagesEquationDialog(),
                                     unsupported: Set<String> = PagesLaTeX.unsupportedCommands) async throws {
        // Refuse what Pages cannot take before anything is sent to Pages (#130).
        let pages = PagesLaTeX.make(equation, unsupported: unsupported)
        // A count only, never the command names (#321).
        Flow.current?.set(.nativeUnsupportedCount, .int(Telemetry.count(pages.unsupported.count)))
        guard pages.unsupported.isEmpty else { throw PagesBridgeError.unsupportedInPagesEquation(pages.unsupported) }
        // The same guards as `commit`: the Pages that runs (#182), no keys into a sheet (#180, #212).
        startOver()
        try usePagesThatRuns()
        guard isTrusted() else { throw PagesBridgeError.noAccessibilityPermission }
        // The user's keys would go into the dialog's LaTeX (#96).
        keyboardHold.hold()
        watchTheMouse()
        do {
            try await insertNative(latex: pages.latex, dialog: dialog)
        } catch {
            let error = stopped(by: error)
            releaseKeys(failed: true)
            throw error
        }
        releaseKeys(failed: false)
    }

    private func insertNative(latex: String, dialog: any NativeEquationDialog) async throws {
        try await bringPagesToFront()
        try refuseIfPagesShowsADialog()
        try await waitUntilPagesIsReady()
        let clipboard = ClipboardLoan.on(pasteboard)
        try await clipboard.waitForTheOtherDevice()
        clipboard.borrow()
        defer { clipboard.giveBack() }
        _ = try await deleteTheMarkOfAStop()
        try await selectTarget()
        try await deleteSelection()
        // A selection the open could not read is kept, as in `commit` (#178, #205): the
        // dialog's Insert would replace it.
        try await keepAnUnknownSelection()
        // As in `commit` (#175): the late answer to a Cmd+C of ours would replace the LaTeX on the
        // clipboard, and look like a new copy of the user's, so their old clipboard was lost.
        if try await settleCopies() { clipboard.copyIsRead() }
        clipboard.keysHandled()
        try clipboard.keepNewCopy() // the dialog writes the LaTeX to the pasteboard
        do {
            try await dialog.insert(latex: latex, pid: app.processIdentifier)
        } catch {
            // Do not leave the dialog open in Pages (#98): the next paste would go into it. But
            // while our Cmd+A and Cmd+V still wait in Pages, they must find the dialog: without it
            // they would replace all the text of the document.
            if clipboard.pasteMayComeLate {
                Diag.log(.native, .error, "the paste may still come: the equation dialog stays open")
            } else {
                dialog.cancel(pid: app.processIdentifier)
            }
            throw error
        }
    }
}
