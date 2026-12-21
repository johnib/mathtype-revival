import ApplicationServices
import Foundation

public enum PagesBridgeError: Error, Equatable, CustomStringConvertible {
    case hotKeyRegistration(OSStatus)
    case noAccessibilityPermission
    case pagesNotRunning
    case pagesNotFrontmost
    case noPagesWindow
    case pasteboardWrite
    case eventCreation
    case axElementNotFound(String)
    case axTimeout(String)
    case axCall(String, AXError)
    case valueMismatch(expected: String, actual: String)
    case selectionNotOnlyEquation
    /// Pages shows a sheet or dialog: nothing was pasted (#180).
    case pagesShowsDialog
    /// Pages did not handle the commit's keys in time: nothing was pasted (#188).
    case keysNotHandled
    /// Pages did not handle the paste in time: the equation may not be in (#188).
    case insertNotConfirmed
    /// A sheet or dialog came up in Pages during the paste: the equation may not be in (#180).
    case pagesShowedDialogDuringInsert
    case selectionChanged
    case noCopyAnswer
    /// The picture is in the document, but a later step failed (the baseline).
    case insertedButNotFinished(String)
    /// Pages' equation dialog does not take these LaTeX commands (#130); nothing was sent.
    case unsupportedInPagesEquation([String])

    public var description: String {
        switch self {
        case .hotKeyRegistration(let s): "RegisterEventHotKey failed (\(s))"
        case .noAccessibilityPermission: "no Accessibility permission for this app"
        case .pagesNotRunning: "Pages is not running"
        case .pagesNotFrontmost: "Pages did not come to the front"
        case .noPagesWindow: "Pages has no document window"
        case .pasteboardWrite: "could not write the pasteboard"
        case .eventCreation: "could not create a keyboard event"
        case .axElementNotFound(let w): "not found: \(w)"
        case .axTimeout(let w): "timeout waiting for \(w)"
        case .axCall(let w, let e): "\(w) -> AXError \(e.rawValue)"
        case .valueMismatch(let e, let a): "field reads \(a), expected \(e)"
        case .selectionNotOnlyEquation: "the selection has more than the equation in it"
        case .keysNotHandled: "Pages did not answer in time (it is busy); nothing was pasted. Close the editor again in a moment"
        case .insertNotConfirmed: "Pages did not answer in time (it is busy); the equation may not be in the document. Check the text, then close the editor again"
        case .pagesShowsDialog: "Pages shows a dialog; nothing was pasted. Close the dialog in Pages, then close the editor again"
        case .pagesShowedDialogDuringInsert:
            "Pages showed a dialog during the paste; the equation may not be in the document. Close the dialog, check the text, then close the editor again"
        case .insertedButNotFinished(let w): "the equation is in the document, but \(w)"
        case .unsupportedInPagesEquation(let c):
            "Pages equations do not support " + c.map { "\\" + $0 }.joined(separator: ", ")
                + ". Close the editor to put the equation in as a picture instead"
        case .noCopyAnswer: "Pages did not answer in time; nothing was changed. Close again to try again"
        case .selectionChanged:
            "the equation is no longer selected in Pages; nothing was deleted. Close again to put it in at the caret"
        }
    }
}
