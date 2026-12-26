// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import ApplicationServices
import Diagnostics
import EditorUI
import Testing
@testable import PagesBridge

/// #310: the codes are frozen. Each code's query name and MTR number is written out here, in
/// an exhaustive switch: a new code does not compile until it is added, and a changed name or
/// number fails.
private func frozen(_ c: DiagCode) -> (String, Int) {
    switch c {
    case .noAccessibilityPermission: ("no_accessibility_permission", 101)
    case .hotKeyRegistration: ("hot_key_registration", 102)
    case .eventTapUnavailable: ("event_tap_unavailable", 103)
    case .eventCreation: ("event_creation", 104)
    case .pagesNotRunning: ("pages_not_running", 201)
    case .pagesNotFrontmost: ("pages_not_frontmost", 202)
    case .noPagesWindow: ("no_pages_window", 203)
    case .pagesShowsDialog: ("pages_shows_dialog", 204)
    case .pasteboardWrite: ("pasteboard_write", 205)
    case .noTextCaret: ("no_text_caret", 206)
    case .keysNotHandled: ("keys_not_handled", 301)
    case .noCopyAnswer: ("no_copy_answer", 302)
    case .selectionChanged: ("selection_changed", 303)
    case .selectionNotOnlyEquation: ("selection_not_only_equation", 304)
    case .pagesLostFront: ("pages_lost_front", 305)
    case .pagesLostFrontPasted: ("pages_lost_front_pasted", 306)
    case .clipboardChanged: ("clipboard_changed", 307)
    case .mouseUsed: ("mouse_used", 308)
    case .clipboardNotHere: ("clipboard_not_here", 309)
    case .insertNotConfirmed: ("insert_not_confirmed", 401)
    case .pagesShowedDialogDuringInsert: ("pages_showed_dialog_during_insert", 402)
    case .insertedButNotFinished: ("inserted_but_not_finished", 403)
    case .equationNotFound: ("equation_not_found", 404)
    case .axCall: ("ax_call", 501)
    case .axTimeout: ("ax_timeout", 502)
    case .axElementNotFound: ("ax_element_not_found", 503)
    case .valueMismatch: ("value_mismatch", 504)
    case .unsupportedInPagesEquation: ("unsupported_in_pages_equation", 601)
    case .equationTextNotTaken: ("equation_text_not_taken", 602)
    case .pdfBuildFailed: ("pdf_build_failed", 701)
    case .payloadDecodeFailed: ("payload_decode_failed", 702)
    case .fontCheckTimeout: ("font_check_timeout", 801)
    case .unknown: ("unknown", 901)
    }
}

@Test func errorCodesAndNumbersAreFrozenAndUnique() {
    for c in DiagCode.allCases {
        #expect(c.rawValue == frozen(c).0, "\(c)")
        #expect(c.number == frozen(c).1, "\(c)")
        #expect(c.reference == "MTR-\(frozen(c).1)")
    }
    #expect(Set(DiagCode.allCases.map(\.rawValue)).count == DiagCode.allCases.count)
    #expect(Set(DiagCode.allCases.map(\.number)).count == DiagCode.allCases.count)
    // The first digit is the area.
    #expect(DiagCode.allCases.allSatisfy { (1...9).contains($0.number / 100) && $0.number % 100 != 0 })
}

/// A code is its name and nothing else: each one comes back from its raw value alone, so no
/// case carries a value (that could hold user content).
@Test func noErrorCodeCarriesAValue() {
    #expect(DiagCode.allCases.count == 33)
    for c in DiagCode.allCases { #expect(DiagCode(rawValue: c.rawValue) == c) }
    for o in FlowOutcome.allCases { #expect(FlowOutcome(rawValue: o.rawValue) == o) }
    #expect(FlowOutcome.allCases.map(\.rawValue)
            == ["ok", "refused", "nothing_inserted", "result_unknown", "inserted_not_finished", "cancelled"])
}

/// One error of each case: its code, outcome, whether the user can fix it, and the
/// description (#310).
private let table: [(PagesBridgeError, DiagCode, FlowOutcome, Bool, String)] = [
    (.hotKeyRegistration(-9878), .hotKeyRegistration, .refused, false, "RegisterEventHotKey failed (-9878)"),
    (.noAccessibilityPermission, .noAccessibilityPermission, .refused, true, "no Accessibility permission for this app"),
    (.pagesNotRunning, .pagesNotRunning, .refused, true, "Pages is not running. Open the document in Pages"),
    (.pagesNotFrontmost, .pagesNotFrontmost, .refused, true, "Pages did not come to the front"),
    (.noPagesWindow, .noPagesWindow, .refused, true, "Pages has no document window"),
    (.pasteboardWrite, .pasteboardWrite, .nothingInserted, false, "could not write the pasteboard"),
    (.eventCreation, .eventCreation, .nothingInserted, false, "could not create a keyboard event"),
    (.axElementNotFound(.baselineShiftField), .axElementNotFound, .nothingInserted, false,
     "not found: Baseline Shift field"),
    (.axTimeout(.moreTextOptionsPopover), .axTimeout, .nothingInserted, false,
     "timeout waiting for More Text Options popover"),
    (.axCall(.perform(.press), .insertButton, .cannotComplete), .axCall, .nothingInserted, false,
     "AXPress Insert -> AXError -25204"),
    (.axCall(.set(.value), .baselineShift, .attributeUnsupported), .axCall, .nothingInserted, false,
     "set AXValue Baseline Shift -> AXError -25205"),
    (.valueMismatch(expected: "-3 pt", actual: "0 pt"), .valueMismatch, .nothingInserted, false,
     "field reads 0 pt, expected -3 pt"),
    (.equationTextNotTaken(expectedLength: 16, actualLength: 3), .equationTextNotTaken, .nothingInserted, false,
     "Pages' equation field did not take the LaTeX (it reads 3 characters, expected 16)"),
    (.selectionNotOnlyEquation, .selectionNotOnlyEquation, .refused, true,
     "the selection is not just one equation in the text. Select only the equation in Pages, then press Cmd+E. In a table, double-click the cell, then double-click the equation, then press Cmd+E"),
    (.selectionNotInTheText, .selectionNotOnlyEquation, .refused, true,
     "more than one object is selected in Pages, or the equation floats on the page. The app can replace only one equation in the text. Click only that one, then press Cmd+E. For an equation that floats: copy it, click in the text where it goes, press Cmd+E and paste it into the editor. Then delete the one that floats"),
    (.noTextCaret, .noTextCaret, .refused, true,
     "Pages has no insertion point in the text; nothing was pasted"),
    (.pagesShowsDialog, .pagesShowsDialog, .refused, true,
     "Pages shows a dialog; nothing was pasted. Close the dialog in Pages first"),
    (.keysNotHandled, .keysNotHandled, .nothingInserted, false,
     "Pages did not answer in time (it is busy); nothing was pasted"),
    (.pagesLostFront(pasted: false), .pagesLostFront, .nothingInserted, false,
     "another app came to the front; nothing was pasted"),
    (.pagesLostFront(pasted: true), .pagesLostFrontPasted, .resultUnknown, false,
     "another app came to the front during the insert; the equation may be in the document but not finished"),
    (.insertNotConfirmed, .insertNotConfirmed, .resultUnknown, false,
     "Pages did not show the equation in time (it is busy, or another program changed the clipboard); the equation may not be in the document"),
    (.pagesShowedDialogDuringInsert, .pagesShowedDialogDuringInsert, .resultUnknown, true,
     "Pages showed a dialog during the paste; the equation may not be in the document. Close the dialog in Pages first"),
    (.selectionChanged, .selectionChanged, .nothingInserted, false,
     "the equation to replace is not selected in Pages, or not alone; nothing was deleted. The old equation stays in the document"),
    (.noCopyAnswer, .noCopyAnswer, .nothingInserted, false,
     "Pages did not answer in time; nothing was changed"),
    (.clipboardNotHere, .clipboardNotHere, .nothingInserted, true,
     "the clipboard has a copy from another device that is not on this Mac yet; nothing was changed. Wait a moment, or copy something on this Mac, then try again"),
    (.clipboardHasAFile, .clipboardNotHere, .nothingInserted, true,
     "the clipboard has a file from another device, such as a photo, and the app would remove it; nothing was changed. Paste the file where you need it. Then copy something on this Mac, and try again"),
    (.clipboardChanged, .clipboardChanged, .nothingInserted, false,
     "another program changed the clipboard while the app read the selection in Pages; nothing was changed in the document"),
    (.otherTextPasted, .clipboardChanged, .nothingInserted, false,
     "another program changed the clipboard directly before the paste, and Pages can have pasted that. Look at the text in Pages; Edit > Undo there takes it out"),
    (.mouseUsed(pasted: false), .mouseUsed, .nothingInserted, true,
     "the mouse was used before the equation was in; nothing was pasted"),
    (.mouseUsed(pasted: true), .mouseUsed, .resultUnknown, true,
     "the mouse was used during the insert; the equation may be in the document, and it may sit too high"),
    (.equationNotFound, .equationNotFound, .resultUnknown, true,
     "the app does not find the equation at the insertion point in Pages. It can be at another place in the document, or not in it"),
    // The old equation: never "nothing was changed" once the app has started to delete it.
    (.stoppedAfterTheDelete(cause: .noCopyAnswer), .noCopyAnswer, .nothingInserted, false,
     "the app stopped after it began to delete the old equation (Pages did not answer in time). Look at the text in Pages: if the old equation is not there, choose Edit > Undo there until it is back"),
    (.insertedButNotFinished(stage: .baseline, cause: .mouseUsed(pasted: true)), .insertedButNotFinished,
     .insertedNotFinished, false,
     "the equation is in the document, but the mouse was used before its baseline was set: it may sit too high"),
    (.insertedButNotFinished(stage: .lastStep, cause: .mouseUsed(pasted: true)), .insertedButNotFinished,
     .insertedNotFinished, false,
     "the equation is in the document, but the mouse was used before the last step: the insertion point may not be after it"),
    // The four texts PagesHost had for a picture in, not finished.
    (.insertedButNotFinished(stage: .baseline, cause: .pagesLostFront(pasted: true)), .insertedButNotFinished,
     .insertedNotFinished, false,
     "the equation is in the document, but another app came to the front before its baseline was set: it may still be selected in Pages"),
    (.insertedButNotFinished(stage: .baseline, cause: .insertNotConfirmed), .insertedButNotFinished,
     .insertedNotFinished, false,
     "the equation is in the document, but Pages did not answer in time before its baseline was set: it may still be selected in Pages"),
    (.insertedButNotFinished(stage: .baseline, cause: .axTimeout(.moreTextOptionsPopover)), .insertedButNotFinished,
     .insertedNotFinished, false,
     "the equation is in the document, but its baseline could not be set (timeout waiting for More Text Options popover)"),
    (.insertedButNotFinished(stage: .lastStep, cause: .pagesLostFront(pasted: true)), .insertedButNotFinished,
     .insertedNotFinished, false,
     "the equation is in the document, but another app came to the front before its last step: it may still be selected in Pages"),
    (.insertedButNotFinished(stage: .zeroWidthSpaceShift, cause: .axTimeout(.zeroWidthSpaceSelect)),
     .insertedButNotFinished, .insertedNotFinished, false,
     "the equation is in the document, but the shift after it could not be reset; text typed next may sit too low (timeout waiting for Pages to select the U+200B (Shift+Right))"),
    (.unsupportedInPagesEquation(["mathbb", "frak"]), .unsupportedInPagesEquation, .refused, true,
     "Pages equations do not support \\mathbb, \\frak. The app can put the equation in as a picture"),
]

@Test(arguments: table.indices)
func eachErrorHasItsCodeOutcomeAndTheSameText(_ i: Int) {
    let (e, code, outcome, fixable, text) = table[i]
    #expect(e.code == code)
    #expect(e.outcome == outcome)
    #expect(e.userFixable == fixable)
    #expect(e.description == text)
}

/// What the next close does is not in the error's own text: only the host knows it, and sometimes no editor is
/// open (#476).
@Test(arguments: table.map(\.0))
func noErrorTextSaysWhatTheNextCloseDoes(_ e: PagesBridgeError) {
    let text = e.description.lowercased()
    #expect(!text.contains("editor again") && !text.contains("close again") && !text.contains("close the editor"))
}

/// Every code a `PagesBridgeError` maps to is in the table, so no case is left out.
@Test func theTableCoversEveryErrorCode() {
    let pagesCodes: Set<DiagCode> = Set(DiagCode.allCases).subtracting(
        [.eventTapUnavailable, .pdfBuildFailed, .payloadDecodeFailed, .fontCheckTimeout, .unknown]) // not PagesBridgeError
    #expect(Set(table.map(\.1)) == pagesCodes)
}

/// #308's error on close: its own code (MTR-701), and nothing went into the document.
@Test func aPictureThatCouldNotBeMadeHasItsCode() {
    #expect(PictureNotMade().code == .pdfBuildFailed)
    #expect(PictureNotMade().code.reference == "MTR-701")
    #expect(PictureNotMade().outcome == .nothingInserted)
}

/// The command names never go into the code: only into the user's alert text.
@Test func theUnsupportedCommandsAreNotInTheCode() {
    let e = PagesBridgeError.unsupportedInPagesEquation(["mathbb"])
    #expect(e.code.rawValue == "unsupported_in_pages_equation")
    #expect(!e.code.reference.contains("mathbb"))
}

/// The alert's "may not be in the document" goes with the outcome now, for the same errors as
/// before (#188, #191).
@Test func aResultNotKnownIsTheSameErrorsAsBefore() {
    for (e, _, _, _, _) in table {
        let before: Bool = switch e {
        case .insertNotConfirmed, .pagesShowedDialogDuringInsert, .pagesLostFront(pasted: true): true
        case .mouseUsed(pasted: true), .equationNotFound: true // added later
        default: false
        }
        #expect(CommitAlert.resultUnknown(e) == before, "\(e.code)")
    }
}

/// Each step's label is the English its error said before #310 (the call sites' text).
@MainActor
@Test func axStepLabelsKeepTheTextOfTheirCallSites() {
    #expect(AXStep.insertEquationMenu.label == "Insert > \(PagesEquationDialog.equationMenuTitle)")
    #expect(Set(AXStep.allCases.map(\.rawValue)).count == AXStep.allCases.count)
    #expect(AXStep.allCases.allSatisfy { $0.rawValue.allSatisfy { $0.isLowercase || $0 == "_" } })
    #expect(AXStep.formatInspector.label == "Format inspector (toolbar or View > Inspector > Format)")
    #expect(AXStep.closedEquationDialog.label == "a closed equation dialog (Pages may not accept this LaTeX)")
}

/// #611: the text of an error begins an alert there: a capital letter, and a full stop at the end.
@Test(arguments: table.map(\.0))
func anAlertBeginsWithAWholeSentence(_ e: PagesBridgeError) throws {
    for alert in [CommitAlert.make(for: e, editorOpen: true), CommitAlert.refusedOpen(e)] {
        let first = try #require(alert.info.components(separatedBy: "\n\n").first)
        #expect(first.first?.isUppercase == true, "\(first)")
        #expect(first.hasSuffix(".") && !first.hasSuffix(".."), "\(first)")
    }
}

/// #611: with a table cell selected, and not its text, both messages say what to do in a table.
@Test func theMessagesSayWhatToDoInATable() {
    let refused = CommitAlert.refusedOpen(.selectionNotOnlyEquation).info
    #expect(!refused.contains("more than the equation"), "not true for a cell with only an equation")
    #expect(refused.contains("In a table, double-click the cell, then double-click the equation, then press Cmd+E."))
    let close = CommitAlert.make(for: PagesBridgeError.noTextCaret, editorOpen: true, next: .putsItIn).info
    #expect(close.contains("In a table, double-click the cell first."))
    #expect(!CommitAlert.make(for: PagesBridgeError.keysNotHandled, editorOpen: true, next: .putsItIn).info.contains("table"))
    #expect(InsertionPoint.missing.contains("double-click the table cell"))
}
