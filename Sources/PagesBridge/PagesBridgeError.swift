// SPDX-License-Identifier: LicenseRef-MITNC-1.0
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
    /// Our equation is selected in Pages, but not as one equation in the text: more than one object is
    /// selected, or the equation floats on the page. What Pages copies is the same for both (#476).
    case selectionNotInTheText
    /// Pages shows a sheet or dialog: nothing was pasted (#180).
    case pagesShowsDialog
    /// Pages has no text insertion point (nothing selected): a paste would make a floating
    /// object. Nothing was pasted (#449).
    case noTextCaret
    /// Pages did not handle the commit's keys in time: nothing was pasted (#188).
    case keysNotHandled
    /// Another app came to the front during the commit: its keys stopped there (#191).
    case pagesLostFront(pasted: Bool)
    /// Pages did not handle the paste in time, or other programs wrote to the clipboard each time the
    /// app looked at the equation with Cmd+C: the equation may not be in (#188).
    case insertNotConfirmed
    /// A sheet or dialog came up in Pages during the paste: the equation may not be in (#180).
    case pagesShowedDialogDuringInsert
    case selectionChanged
    case noCopyAnswer
    /// Other programs wrote to the clipboard each time Pages answered our Cmd+C: the selection in
    /// Pages is not known. Nothing was changed.
    case clipboardChanged
    /// Another program wrote to the clipboard directly before a Cmd+V of ours: Pages pasted that.
    case otherTextPasted
    /// The clipboard has a copy from another device, and its content did not come to this Mac in time: a write
    /// of ours would lose it. Nothing was changed (#484).
    case clipboardNotHere
    /// The clipboard has a file from another device, such as a photo. macOS does not let an app read that file or
    /// put its address back, so a write of ours would lose it. Nothing was changed (#484).
    case clipboardHasAFile
    /// The user used the mouse during the commit: the caret or the selection in Pages is not
    /// what the app saw, and Pages can keep our keys or throw them away.
    case mouseUsed(pasted: Bool)
    /// The app put the equation in, but it is not before the caret: it can be in another place, or
    /// not in the document.
    case equationNotFound
    /// `cause` stopped the commit after the app had started to delete the old equation.
    case stoppedAfterTheDelete(cause: PagesBridgeError)
    /// The picture is in the document, but a later step failed (the baseline). `cause` is
    /// the error that stopped it, when it is one of ours.
    case insertedButNotFinished(stage: FinishStage, cause: PagesBridgeError?)
    /// Pages' equation dialog does not take these LaTeX commands (#130); nothing was sent.
    case unsupportedInPagesEquation([String])

    /// The keys have to stop at once: they would go to another app, or to a place that the app has
    /// not looked at.
    public var stopsTheKeys: Bool {
        switch self {
        case .pagesLostFront, .mouseUsed: true
        default: false
        }
    }

    /// What happened. What to do next is not here: that comes from what the next close does
    /// (`CommitAlert`, `PagesHost.nextClose`).
    public var description: String {
        switch self {
        case .hotKeyRegistration(let s): "RegisterEventHotKey failed (\(s))"
        case .noAccessibilityPermission: "no Accessibility permission for this app"
        case .pagesNotRunning: "Pages is not running. Open the document in Pages"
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
        case .selectionNotOnlyEquation: "the selection is not just one equation in the text. Select only the equation in Pages, then press Cmd+E. In a table, double-click the cell, then double-click the equation, then press Cmd+E"
        case .selectionNotInTheText:
            "more than one object is selected in Pages, or the equation floats on the page. The app can replace only one equation in the text. Click only that one, then press Cmd+E. For an equation that floats: copy it, click in the text where it goes, press Cmd+E and paste it into the editor. Then delete the one that floats"
        case .pagesLostFront(let pasted):
            pasted
                ? "another app came to the front during the insert; the equation may be in the document but not finished"
                : "another app came to the front; nothing was pasted"
        case .keysNotHandled: "Pages did not answer in time (it is busy); nothing was pasted"
        case .insertNotConfirmed: "Pages did not show the equation in time (it is busy, or another program changed the clipboard); the equation may not be in the document"
        case .pagesShowsDialog: "Pages shows a dialog; nothing was pasted. Close the dialog in Pages first"
        case .noTextCaret: "Pages has no insertion point in the text; nothing was pasted"
        case .pagesShowedDialogDuringInsert:
            "Pages showed a dialog during the paste; the equation may not be in the document. Close the dialog in Pages first"
        case .mouseUsed(let pasted):
            pasted
                ? "the mouse was used during the insert; the equation may be in the document, and it may sit too high"
                : "the mouse was used before the equation was in; nothing was pasted"
        case .equationNotFound:
            "the app does not find the equation at the insertion point in Pages. It can be at another place in the document, or not in it"
        case .stoppedAfterTheDelete(let cause):
            "the app stopped after it began to delete the old equation (\(cause.reason)). Look at the text in Pages: if the old equation is not there, choose Edit > Undo there until it is back"
        case .insertedButNotFinished(let stage, let cause): "the equation is in the document, but " + Self.unfinished(stage, cause)
        case .unsupportedInPagesEquation(let c):
            "Pages equations do not support " + c.map { "\\" + $0 }.joined(separator: ", ")
                + ". The app can put the equation in as a picture"
        case .noCopyAnswer: "Pages did not answer in time; nothing was changed"
        case .clipboardChanged:
            "another program changed the clipboard while the app read the selection in Pages; nothing was changed in the document"
        case .otherTextPasted:
            "another program changed the clipboard directly before the paste, and Pages can have pasted that. Look at the text in Pages; Edit > Undo there takes it out"
        case .clipboardNotHere:
            "the clipboard has a copy from another device that is not on this Mac yet; nothing was changed. Wait a moment, or copy something on this Mac, then try again"
        case .clipboardHasAFile:
            "the clipboard has a file from another device, such as a photo, and the app would remove it; nothing was changed. Paste the file where you need it. Then copy something on this Mac, and try again"
        case .selectionChanged:
            "the equation to replace is not selected in Pages, or not alone; nothing was deleted. The old equation stays in the document"
        }
    }

    /// Why the keys stopped, with nothing about the document.
    private var reason: String {
        switch self {
        case .pagesLostFront: "another app came to the front"
        case .mouseUsed: "the mouse was used"
        case .keysNotHandled, .noCopyAnswer, .insertNotConfirmed: "Pages did not answer in time"
        case .clipboardChanged, .otherTextPasted: "another program changed the clipboard"
        case .clipboardNotHere, .clipboardHasAFile: "a copy from another device came to the clipboard"
        case .pagesShowsDialog: "Pages shows a dialog"
        case .noTextCaret: "Pages has no insertion point in the text"
        case .selectionChanged: "the selection in Pages changed"
        default: description
        }
    }

    private static func unfinished(_ stage: FinishStage, _ cause: PagesBridgeError?) -> String {
        let because = cause.map { " (\($0))" } ?? ""
        switch (stage, cause) {
        case (.baseline, .pagesLostFront?):
            return "another app came to the front before its baseline was set: it may still be selected in Pages"
        case (.baseline, .mouseUsed?):
            return "the mouse was used before its baseline was set: it may sit too high"
        case (.lastStep, .mouseUsed?):
            return "the mouse was used before the last step: the insertion point may not be after it"
        case (.baseline, .insertNotConfirmed?):
            return "Pages did not answer in time before its baseline was set: it may still be selected in Pages"
        case (.baseline, _):
            return "its baseline could not be set" + because
        case (.lastStep, .insertNotConfirmed?):
            return "Pages did not answer in time before the last step: it may still be selected in Pages"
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
        case .insertedButNotFinished(_, let cause?), .stoppedAfterTheDelete(let cause): cause.axStep
        default: nil
        }
    }

    public var axErrorCode: Int? {
        switch self {
        case .axCall(_, _, let e): Int(e.rawValue)
        case .insertedButNotFinished(_, let cause?), .stoppedAfterTheDelete(let cause): cause.axErrorCode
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
        case .selectionNotOnlyEquation, .selectionNotInTheText: .selectionNotOnlyEquation
        case .pagesShowsDialog: .pagesShowsDialog
        case .noTextCaret: .noTextCaret
        case .keysNotHandled: .keysNotHandled
        case .pagesLostFront(let pasted): pasted ? .pagesLostFrontPasted : .pagesLostFront
        case .insertNotConfirmed: .insertNotConfirmed
        case .pagesShowedDialogDuringInsert: .pagesShowedDialogDuringInsert
        case .selectionChanged: .selectionChanged
        case .noCopyAnswer: .noCopyAnswer
        case .clipboardChanged, .otherTextPasted: .clipboardChanged
        case .clipboardNotHere, .clipboardHasAFile: .clipboardNotHere
        case .mouseUsed: .mouseUsed
        case .equationNotFound: .equationNotFound
        case .stoppedAfterTheDelete(let cause): cause.code
        case .insertedButNotFinished: .insertedButNotFinished
        case .unsupportedInPagesEquation: .unsupportedInPagesEquation
        }
    }

    /// What the error left in the document.
    public var outcome: FlowOutcome {
        switch self {
        case .hotKeyRegistration, .noAccessibilityPermission, .pagesNotRunning, .pagesNotFrontmost,
             .noPagesWindow, .pagesShowsDialog, .noTextCaret, .selectionNotOnlyEquation, .selectionNotInTheText,
             .unsupportedInPagesEquation:
            .refused
        case .pasteboardWrite, .eventCreation, .axElementNotFound, .axTimeout, .axCall, .valueMismatch,
             .equationTextNotTaken, .keysNotHandled, .selectionChanged, .noCopyAnswer, .clipboardChanged,
             .otherTextPasted, .clipboardNotHere, .clipboardHasAFile:
            .nothingInserted
        case .pagesLostFront(let pasted), .mouseUsed(let pasted): pasted ? .resultUnknown : .nothingInserted
        case .insertNotConfirmed, .pagesShowedDialogDuringInsert, .equationNotFound: .resultUnknown
        case .stoppedAfterTheDelete: .nothingInserted
        case .insertedButNotFinished: .insertedNotFinished
        }
    }

    /// The user can fix the cause (grant a permission, open or bring Pages, close a dialog,
    /// change the selection or the LaTeX), as opposed to a timing or Accessibility failure.
    public var userFixable: Bool {
        switch self {
        case .noAccessibilityPermission, .pagesNotRunning, .pagesNotFrontmost, .noPagesWindow,
             .pagesShowsDialog, .noTextCaret, .pagesShowedDialogDuringInsert, .selectionNotOnlyEquation,
             .selectionNotInTheText, .unsupportedInPagesEquation, .mouseUsed, .equationNotFound,
             .clipboardNotHere, .clipboardHasAFile:
            true
        case .stoppedAfterTheDelete(let cause):
            cause.userFixable
        default:
            false
        }
    }
}
