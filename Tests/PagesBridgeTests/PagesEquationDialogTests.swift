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
