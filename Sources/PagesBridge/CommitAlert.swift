import Diagnostics
import Foundation

/// What the alert for a failed commit says, and what it offers (the app shows it).
public struct CommitAlert: Equatable, Sendable {
    public var message: String
    public var info: String
    /// Buttons, the default first.
    public var buttons: [String]
    /// The first button brings Pages to the front: its dialog can be behind the editor (#190).
    public var firstButtonShowsPages: Bool

    public static let showPagesDialogTitle = "Show the Dialog in Pages"

    /// `dialog`: what Pages showed, for an error about a dialog (`PagesHost.seenDialog`).
    /// `trace`: the failed flow's trace; the alert ends with "Error MTR-### · Reference
    /// <first 8 hex of it>" (#321), so a user's report leads to the trace and to the local
    /// diagnostics file.
    public static func make(for error: Error, editorOpen: Bool, dialog: PagesDialog? = nil,
                            trace: TraceID? = nil) -> CommitAlert {
        var a = makeText(for: error, editorOpen: editorOpen, dialog: dialog)
        a.info += "\n\n" + ErrorReference.line(code: (error as? DiagnosableError)?.code ?? .unknown, trace: trace)
        return a
    }

    private static func makeText(for error: Error, editorOpen: Bool, dialog: PagesDialog?) -> CommitAlert {
        var a = CommitAlert(message: "The equation could not be put into the document.",
                            info: String(describing: error), buttons: ["OK"], firstButtonShowsPages: false)
        if let code = (error as? PagesBridgeError)?.code, code == .pagesShowsDialog || code == .pagesShowedDialogDuringInsert,
           let sentence = dialog?.sentence(pasted: code == .pagesShowedDialogDuringInsert) {
            a.info += "\n\n" + sentence
        }
        if case PagesBridgeError.insertedButNotFinished = error {
            a.message = "The equation is in the document, but not finished."
        }
        let unknown = Self.resultUnknown(error)
        if unknown { a.message = "The equation may not be in the document." }
        if case PagesBridgeError.pagesShowsDialog = error {
            // Pages' sheet sits on its document window, often right behind the editor.
            a.info += "\n\nThe dialog is on the Pages document window, maybe behind this editor. "
                + "\(showPagesDialogTitle) puts the editor aside, with the equation; press Cmd+E in Pages to come back to it."
            a.buttons = [showPagesDialogTitle, "OK"]
            a.firstButtonShowsPages = true
        }
        if editorOpen {
            if case PagesBridgeError.insertedButNotFinished(_, .mouseUsed?) = error {
                // The insertion point is where the user clicked.
                a.info += "\n\nThe equation is still in the editor. To replace the one in the document, click it in Pages, then close the editor again."
            } else if case PagesBridgeError.equationNotFound = error {
                a.info += "\n\nThe equation is still in the editor."
            } else if case PagesBridgeError.stoppedAfterTheDelete(.noTextCaret) = error {
                // A floating equation: with Undo and a click on it the same would happen again.
                a.info += "\n\nThe equation is still in the editor. Click in the text in Pages where it goes, then close the editor again."
            } else if case PagesBridgeError.stoppedAfterTheDelete = error {
                a.info += "\n\nThe equation is still in the editor. Close it again to put it in at the insertion point. "
                    + "If you use Undo, click the old equation before you close the editor: the new one then replaces it."
            } else if case PagesBridgeError.insertedButNotFinished = error {
                a.info += "\n\nThe equation is still in the editor. Close it again to replace it."
            } else if unknown {
                a.info += "\n\nThe equation is still in the editor. Check the text in Pages first: closing it again puts it in at the caret."
            } else {
                a.info += "\n\nThe equation is still in the editor. Close it again to put it in."
            }
        }
        return a
    }

    /// Show the alert now only while Pages or our app is in front. With another app in front
    /// the user chose it: taking the front for the alert lost the keys typed there (#195).
    public static func showNow(front: pid_t?, pages: pid_t?, me: pid_t) -> Bool {
        guard let front else { return false }
        return front == me || front == pages
    }

    /// The paste was sent but its result is not known (#188, #191).
    static func resultUnknown(_ error: Error) -> Bool {
        (error as? PagesBridgeError)?.outcome == .resultUnknown
    }
}
