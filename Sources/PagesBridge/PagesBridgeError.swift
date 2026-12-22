import ApplicationServices
import Diagnostics
import Foundation

public indirect enum PagesBridgeError: Error, Equatable, CustomStringConvertible, DiagnosableError {
    case hotKeyRegistration(OSStatus)
    case noAccessibilityPermission
    case pagesNotRunning
    case pagesNotFrontmost
    case noPagesWindow
    case pasteboardWrite
    case eventCreation
    case axElementNotFound(AXStep)
    case axTimeout(AXStep)
    case axCall(AXCall, AXStep, AXError)
    /// A field did not take our value. Only for our own values (the Baseline Shift points):
    /// the description goes to the public log.
    case valueMismatch(expected: String, actual: String)
    /// Pages' equation dialog did not read back the LaTeX; lengths only, never the text (#206).
    case equationTextNotTaken(expectedLength: Int, actualLength: Int)
    case selectionNotOnlyEquation
    /// Pages shows a sheet or dialog: nothing was pasted (#180).
    case pagesShowsDialog
    /// Pages has no text insertion point (nothing selected): a paste would make a floating
    /// object. Nothing was pasted (#449).
    case noTextCaret
    /// Pages did not handle the commit's keys in time: nothing was pasted (#188).
    case keysNotHandled
    /// Another app came to the front during the commit: its keys stopped there (#191).
    case pagesLostFront(pasted: Bool)
    /// Pages did not handle the paste in time: the equation may not be in (#188).
    case insertNotConfirmed
    /// A sheet or dialog came up in Pages during the paste: the equation may not be in (#180).
    case pagesShowedDialogDuringInsert
    case selectionChanged
    case noCopyAnswer
    /// Other programs wrote to the clipboard each time Pages answered our Cmd+C: the selection in
    /// Pages is not known. Nothing was changed.
    case clipboardChanged
    /// The picture is in the document, but a later step failed (the baseline). `cause` is
    /// the error that stopped it, when it is one of ours.
    case insertedButNotFinished(stage: FinishStage, cause: PagesBridgeError?)
    /// Pages' equation dialog does not take these LaTeX commands (#130); nothing was sent.
    case unsupportedInPagesEquation([String])

    public var isLostFront: Bool {
        if case .pagesLostFront = self { return true }
        return false
    }

    public var description: String {
        switch self {
        case .hotKeyRegistration(let s): "RegisterEventHotKey failed (\(s))"
        case .noAccessibilityPermission: "no Accessibility permission for this app"
        case .pagesNotRunning: "Pages is not running"
        case .pagesNotFrontmost: "Pages did not come to the front"
        case .noPagesWindow: "Pages has no document window"
        case .pasteboardWrite: "could not write the pasteboard"
        case .eventCreation: "could not create a keyboard event"
        case .axElementNotFound(let step): "not found: \(step.label)"
        case .axTimeout(let step): "timeout waiting for \(step.label)"
        case .axCall(let call, let step, let e): "\(call.text) \(step.label) -> AXError \(e.rawValue)"
        case .valueMismatch(let e, let a): "field reads \(a), expected \(e)"
        case .equationTextNotTaken(let e, let a):
            "Pages' equation field did not take the LaTeX (it reads \(a) characters, expected \(e))"
        case .selectionNotOnlyEquation: "the selection has more than the equation in it"
        case .pagesLostFront(let pasted):
            pasted
                ? "another app came to the front during the insert; the equation may be in the document but not finished. Check the text, then close the editor again"
                : "another app came to the front; nothing was pasted. Close the editor again with Pages in front"
        case .keysNotHandled: "Pages did not answer in time (it is busy); nothing was pasted. Close the editor again in a moment"
        case .insertNotConfirmed: "Pages did not answer in time (it is busy); the equation may not be in the document. Check the text, then close the editor again"
        case .pagesShowsDialog: "Pages shows a dialog; nothing was pasted. Close the dialog in Pages, then close the editor again"
        case .noTextCaret: "Pages has no insertion point in the text; nothing was pasted. Click in the text in Pages where the equation goes, then close the editor again"
        case .pagesShowedDialogDuringInsert:
            "Pages showed a dialog during the paste; the equation may not be in the document. Close the dialog, check the text, then close the editor again"
        case .insertedButNotFinished(let stage, let cause): "the equation is in the document, but " + Self.unfinished(stage, cause)
        case .unsupportedInPagesEquation(let c):
            "Pages equations do not support " + c.map { "\\" + $0 }.joined(separator: ", ")
                + ". Close the editor to put the equation in as a picture instead"
        case .noCopyAnswer: "Pages did not answer in time; nothing was changed. Close again to try again"
        case .clipboardChanged:
            "another program changed the clipboard while the app read the selection in Pages; nothing was changed in the document. Close again to try again"
        case .selectionChanged:
            "the equation is no longer selected in Pages; nothing was deleted. Close again to put it in at the caret"
        }
    }

    private static func unfinished(_ stage: FinishStage, _ cause: PagesBridgeError?) -> String {
        let because = cause.map { " (\($0))" } ?? ""
        switch (stage, cause) {
        case (.baseline, .pagesLostFront?):
            return "another app came to the front before its baseline was set: it may still be selected in Pages"
        case (.baseline, .insertNotConfirmed?):
            return "Pages did not answer in time before its baseline was set: it may still be selected in Pages"
        case (.baseline, _):
            return "its baseline could not be set" + because
        case (.lastStep, _):
            return "another app came to the front before its last step: it may still be selected in Pages"
        case (.zeroWidthSpaceShift, _):
            return "the shift after it could not be reset; text typed next may sit too low" + because
        }
    }

    /// The Accessibility step that failed and its AXError, for the traces (#320); the cause
    /// of an insert that did not finish counts.
    public var axStep: AXStep? {
        switch self {
        case .axElementNotFound(let s), .axTimeout(let s), .axCall(_, let s, _): s
        case .insertedButNotFinished(_, let cause?): cause.axStep
        default: nil
        }
    }

    public var axErrorCode: Int? {
        switch self {
        case .axCall(_, _, let e): Int(e.rawValue)
        case .insertedButNotFinished(_, let cause?): cause.axErrorCode
        default: nil
        }
    }

    /// The stable code (#310): what telemetry and the alert's reference use, never the text.
    public var code: DiagCode {
        switch self {
        case .hotKeyRegistration: .hotKeyRegistration
        case .noAccessibilityPermission: .noAccessibilityPermission
        case .pagesNotRunning: .pagesNotRunning
        case .pagesNotFrontmost: .pagesNotFrontmost
        case .noPagesWindow: .noPagesWindow
        case .pasteboardWrite: .pasteboardWrite
        case .eventCreation: .eventCreation
        case .axElementNotFound: .axElementNotFound
        case .axTimeout: .axTimeout
        case .axCall: .axCall
        case .valueMismatch: .valueMismatch
        case .equationTextNotTaken: .equationTextNotTaken
        case .selectionNotOnlyEquation: .selectionNotOnlyEquation
        case .pagesShowsDialog: .pagesShowsDialog
        case .noTextCaret: .noTextCaret
        case .keysNotHandled: .keysNotHandled
        case .pagesLostFront(let pasted): pasted ? .pagesLostFrontPasted : .pagesLostFront
        case .insertNotConfirmed: .insertNotConfirmed
        case .pagesShowedDialogDuringInsert: .pagesShowedDialogDuringInsert
        case .selectionChanged: .selectionChanged
        case .noCopyAnswer: .noCopyAnswer
        case .clipboardChanged: .clipboardChanged
        case .insertedButNotFinished: .insertedButNotFinished
        case .unsupportedInPagesEquation: .unsupportedInPagesEquation
        }
    }

    /// What the error left in the document.
    public var outcome: FlowOutcome {
        switch self {
        case .hotKeyRegistration, .noAccessibilityPermission, .pagesNotRunning, .pagesNotFrontmost,
             .noPagesWindow, .pagesShowsDialog, .noTextCaret, .selectionNotOnlyEquation, .unsupportedInPagesEquation:
            .refused
        case .pasteboardWrite, .eventCreation, .axElementNotFound, .axTimeout, .axCall, .valueMismatch,
             .equationTextNotTaken, .keysNotHandled, .selectionChanged, .noCopyAnswer, .clipboardChanged:
            .nothingInserted
        case .pagesLostFront(let pasted): pasted ? .resultUnknown : .nothingInserted
        case .insertNotConfirmed, .pagesShowedDialogDuringInsert: .resultUnknown
        case .insertedButNotFinished: .insertedNotFinished
        }
    }

    /// The user can fix the cause (grant a permission, open or bring Pages, close a dialog,
    /// change the selection or the LaTeX), as opposed to a timing or Accessibility failure.
    public var userFixable: Bool {
        switch self {
        case .noAccessibilityPermission, .pagesNotRunning, .pagesNotFrontmost, .noPagesWindow,
             .pagesShowsDialog, .noTextCaret, .pagesShowedDialogDuringInsert, .selectionNotOnlyEquation,
             .unsupportedInPagesEquation:
            true
        default:
            false
        }
    }
}
