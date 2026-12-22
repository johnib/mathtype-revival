// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Carbon.HIToolbox
import Testing
@testable import PagesBridge

@MainActor
@Test func equationDialogOpensWithCommandOptionE() {
    #expect(PagesEquationDialog.openKey.code == CGKeyCode(kVK_ANSI_E))
    #expect(PagesEquationDialog.openKey.flags == [.maskCommand, .maskAlternate])
    #expect(PagesEquationDialog.equationMenuTitle == "Equation\u{2026}")
    #expect(PagesEquationDialog.menuTitle == "Insert as Pages Equation (LaTeX)")
}

/// #245: Pages did the Insert press but answered kAXErrorCannotComplete (-25204): the app said
/// the equation could not be put in, kept it in the editor, and a Cmd+W then added it again
/// as a picture. The dialog closing is the check, not the press's answer.
@MainActor
@Test func anInsertPressAnsweredCannotCompleteCountsWhenTheDialogCloses() async throws {
    let cannotComplete = PagesBridgeError.axCall(.perform(.press), .insertButton, .cannotComplete)
    try await PagesEquationDialog.pressInsert(press: { throw cannotComplete }, dialogClosed: { _ in true }, timeout: 3)
    // The dialog still open: not known (#251).
    await #expect(throws: PagesBridgeError.insertNotConfirmed) {
        try await PagesEquationDialog.pressInsert(press: { throw cannotComplete }, dialogClosed: { _ in false }, timeout: 3)
    }
    // Any other failure of the press: not pressed, the dialog is not waited for.
    var waited = false
    await #expect(throws: PagesBridgeError.axCall(.perform(.press), .insertButton, .actionUnsupported)) {
        try await PagesEquationDialog.pressInsert(press: { throw PagesBridgeError.axCall(.perform(.press), .insertButton, .actionUnsupported) },
                                                  dialogClosed: { _ in waited = true; return true }, timeout: 3)
    }
    #expect(!waited)
}

/// #251: after a -25204 press the dialog took more than the normal 3 s to close (Pages busy):
/// the app said the equation could not be put in, and a Cmd+W added a copy. After no answer
/// the wait is longer; a dialog still open then is "not known", not "could not be put".
@MainActor
@Test func afterNoAnswerTheDialogGetsLongerToCloseAndStillOpenIsNotKnown() async throws {
    let cannotComplete = PagesBridgeError.axCall(.perform(.press), .insertButton, .cannotComplete)
    var waits: [TimeInterval] = []
    // Closes after 5 s.
    try await PagesEquationDialog.pressInsert(press: { throw cannotComplete },
                                              dialogClosed: { waits.append($0); return $0 >= 5 }, timeout: 3)
    #expect(waits.allSatisfy { $0 > 3 })
    // Still open: the result is not known (the alert says "may not be in").
    await #expect(throws: PagesBridgeError.insertNotConfirmed) {
        try await PagesEquationDialog.pressInsert(press: { throw cannotComplete }, dialogClosed: { _ in false }, timeout: 3)
    }
    // A press that was answered: the normal wait, and "could not be put" as before.
    waits = []
    await #expect(throws: PagesBridgeError.axElementNotFound(.closedEquationDialog)) {
        try await PagesEquationDialog.pressInsert(press: {}, dialogClosed: { waits.append($0); return false }, timeout: 3)
    }
    #expect(waits == [3])
}
