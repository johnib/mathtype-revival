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
    let cannotComplete = PagesBridgeError.axCall("AXPress Insert", .cannotComplete)
    try await PagesEquationDialog.pressInsert(press: { throw cannotComplete }, dialogClosed: { true })
    // The dialog still open: not in, as before.
    await #expect(throws: PagesBridgeError.axElementNotFound("a closed equation dialog (Pages may not accept this LaTeX)")) {
        try await PagesEquationDialog.pressInsert(press: { throw cannotComplete }, dialogClosed: { false })
    }
    // Any other failure of the press: not pressed, the dialog is not waited for.
    var waited = false
    await #expect(throws: PagesBridgeError.axCall("AXPress Insert", .actionUnsupported)) {
        try await PagesEquationDialog.pressInsert(press: { throw PagesBridgeError.axCall("AXPress Insert", .actionUnsupported) },
                                                  dialogClosed: { waited = true; return true })
    }
    #expect(!waited)
}
