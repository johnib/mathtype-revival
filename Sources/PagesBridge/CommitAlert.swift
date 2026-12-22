// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import Foundation

/// What the next close of the editor does with the equation (`PagesHost.nextClose`).
public enum NextClose: CaseIterable, Sendable {
    /// It goes in at the insertion point.
    case putsItIn
    /// It replaces the equation that was opened, when that one is selected.
    case replacesTheOldOne
    /// It replaces the equation in the document when that one is clicked (or directly before the insertion
    /// point), else it goes in at the insertion point.
    case replacesItOrPutsItIn
    /// The same, but when the app does not find the equation it stops one time (MTR-404).
    case looksForItFirst
}

/// What the alert for a failed commit says, and what it offers (the app shows it).
public struct CommitAlert: Equatable, Sendable {
    public var message: String
    public var info: String
    /// Buttons, the default first.
    public var buttons: [String]
    /// The first button brings Pages to the front: its dialog can be behind the editor (#190).
    public var firstButtonShowsPages: Bool

    public static let showPagesDialogTitle = "Show the Dialog in Pages"

    /// `next`: what the next close does (`PagesHost.nextClose`). `emptied`: the editor closed with an empty
    /// equation, and is gone.
    /// `dialog`: what Pages showed, for an error about a dialog (`PagesHost.seenDialog`).
    /// `trace`: the failed flow's trace; the alert ends with "Error MTR-### · Reference
    /// <first 8 hex of it>" (#321), so a user's report leads to the trace and to the local
    /// diagnostics file.
    public static func make(for error: Error, editorOpen: Bool, next: NextClose? = nil, emptied: Bool = false,
                            dialog: PagesDialog? = nil, trace: TraceID? = nil) -> CommitAlert {
        var a = CommitAlert(message: "The equation could not be put into the document.",
                            info: sentences(error), buttons: ["OK"], firstButtonShowsPages: false)
        if let code = (error as? PagesBridgeError)?.code, code == .pagesShowsDialog || code == .pagesShowedDialogDuringInsert,
           let sentence = dialog?.sentence(pasted: code == .pagesShowedDialogDuringInsert) {
            a.info += "\n\n" + sentence
        }
        if case PagesBridgeError.insertedButNotFinished = error {
            a.message = "The equation is in the document, but not finished."
        } else if resultUnknown(error) {
            a.message = "The equation may not be in the document."
        }
        if case PagesBridgeError.pagesShowsDialog = error {
            // Pages' sheet sits on its document window, often right behind the editor.
            a.info += "\n\nThe dialog is on the Pages document window"
            a.info += editorOpen
                ? ", maybe behind this editor. \(showPagesDialogTitle) puts the editor aside, with the equation; press Cmd+E in Pages to come back to it."
                : "."
            a.buttons = [showPagesDialogTitle, "OK"]
            a.firstButtonShowsPages = true
        }
        if editorOpen {
            a.info += "\n\nThe equation is still in the editor." + whatToDo(after: error, next).map { " " + $0 }.joined()
        } else if emptied {
            a.message = "The equation could not be taken out of the document."
            a.info += "\n\nThe editor is closed. If the equation is still in the document, click it there and press Delete."
        }
        a.info += "\n\n" + ErrorReference.line(code: (error as? DiagnosableError)?.code ?? .unknown, trace: trace)
        return a
    }

    /// What the user does to get one equation, the new one. Each sentence must be true for `next`: a test
    /// does what the text says.
    private static func whatToDo(after error: Error, _ next: NextClose?) -> [String] {
        guard let e = error as? PagesBridgeError else { return ["Change it, then close the editor to try again."] }
        if e.outcome == .insertedNotFinished { return ["In Pages, click the equation, then close the editor to replace it."] }
        let click = "In Pages, click in the text where it goes, then close the editor to put it in."
            + (e == .noTextCaret ? " In a table, double-click the cell first." : "")
        // It floated on the page: with Undo and a click on it the same would happen again.
        if e == .stoppedAfterTheDelete(cause: .noTextCaret) { return [click] }
        let replace = "If the equation is in the document, click it there, then close the editor to replace it."
        let putIn = "If it is not there, click in the text where it goes, then close the editor to put it in."
        return switch next {
        case nil: []
        case .putsItIn? where resultUnknown(e): // a Pages equation: the app cannot replace it
            ["If the equation is in the document, empty the editor and close it.", putIn]
        case .putsItIn?: [click]
        case .replacesTheOldOne?: ["In Pages, click the old equation, then close the editor to replace it."]
        case .replacesItOrPutsItIn?: [replace, putIn]
        case .looksForItFirst?:
            [replace, "If it is not there, click in the text where it goes, then close the editor two times: "
                + "the first close looks for the equation again (MTR-404), the second one puts it in."]
        }
    }

    /// For a Cmd+E that opens no editor.
    public static func refusedOpen(_ error: PagesBridgeError, trace: TraceID? = nil) -> CommitAlert {
        CommitAlert(message: "The editor cannot open this selection.",
                    info: sentences(error) + "\n\n" + ErrorReference.line(code: error.code, trace: trace),
                    buttons: ["OK"], firstButtonShowsPages: false)
    }

    /// The text of `error` can also stand in the middle of a sentence: here with a capital letter and a full stop.
    private static func sentences(_ error: Error) -> String {
        let text = String(describing: error)
        return text.prefix(1).uppercased() + text.dropFirst() + (text.hasSuffix(".") ? "" : ".")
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
