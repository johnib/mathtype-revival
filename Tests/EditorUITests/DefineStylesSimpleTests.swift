// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
@testable import EditorUI

// #221: Define Styles, Simple mode, and the Help button of the Define dialogs.
// The tests call the controls' actions: performClick on a radio button once ended the whole
// EditorUITests process with exit 0 and no summary (#222).

@MainActor
private func freshSettings(_ name: String = #function) -> EditorSettings {
    EditorSettings(defaults: testDefaults(name))
}

/// The MathType 7 docs (DL7, Define Styles, Simple): the primary font goes to Text, Function,
/// Variable, Vector-Matrix and Number (Vector-Matrix bold, Variable italic by its box); the
/// first Greek and math font to L.C. Greek, U.C. Greek and Symbol (L.C. Greek italic by its box),
/// the second to Extra Math. User 1 and User 2 do not change.
@Test(.noVisibleWindows, .ownDefaults) func simpleStylesMapOntoTheAdvancedRows() {
    let s = SimpleStyles(primary: "Helvetica", greek: "Symbol", extra: "STIX Two Math",
                         italicVariables: false, italicLowerCaseGreek: true)
    let out = s.applied(to: EditorSettings.factoryStyles)
    #expect(out[.text] == StyleFont("Helvetica") && out[.function] == StyleFont("Helvetica"))
    #expect(out[.number] == StyleFont("Helvetica"))
    #expect(out[.variable] == StyleFont("Helvetica"), "italic variables off")
    #expect(out[.vectorMatrix] == StyleFont("Helvetica", bold: true))
    #expect(out[.lcGreek] == StyleFont("Symbol", italic: true) && out[.ucGreek] == StyleFont("Symbol"))
    #expect(out[.symbol] == StyleFont("Symbol") && out[.extraMath] == StyleFont("STIX Two Math"))
    #expect(out[.user1] == EditorSettings.factoryStyles[.user1] && out[.user2] == EditorSettings.factoryStyles[.user2])
}

@Test(.noVisibleWindows, .ownDefaults) func factoryStylesAreSimpleAndOtherStylesAreNot() throws {
    let s = try #require(SimpleStyles(EditorSettings.factoryStyles))
    #expect(s == SimpleStyles(primary: "Times", greek: "Symbol", extra: "STIX Two Math",
                              italicVariables: true, italicLowerCaseGreek: true))
    var mixed = EditorSettings.factoryStyles
    mixed[.function] = StyleFont("Courier")
    #expect(SimpleStyles(mixed) == nil, "Function differs from Text: only Advanced shows it")
    mixed = EditorSettings.factoryStyles
    mixed[.text] = StyleFont("Times", bold: true)
    #expect(SimpleStyles(mixed) == nil)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func defineStylesSimpleModeWritesTheMappedStyles() throws {
    let settings = freshSettings()
    let d = DefineStylesDialog(settings: settings)
    d.show(on: nil)
    #expect(d.simpleButton.title == "Simple" && d.advancedButton.title == "Advanced")
    #expect(d.isSimple, "factory styles fit Simple: it opens there")
    #expect(d.primaryFont.titleOfSelectedItem == "Times")
    #expect(d.greekFonts.titleOfSelectedItem == "Symbol and STIX Two Math")
    #expect(d.italicVariables.state == .on && d.italicLowerCaseGreek.state == .on)
    #expect(d.rows.values.allSatisfy { $0.font.isHidden }, "Advanced rows hidden in Simple")
    d.primaryFont.selectItem(withTitle: "Courier")
    d.italicVariables.state = .off
    d.pressOK()
    #expect(settings.styles[.variable] == StyleFont("Courier"))
    #expect(settings.styles[.vectorMatrix] == StyleFont("Courier", bold: true))
    // Advanced shows the mapped rows; a change there that Simple cannot show opens in Advanced.
    d.show(on: nil)
    d.modeChanged(d.advancedButton)
    #expect(!d.isSimple && d.rows[.text]?.font.isHidden == false)
    #expect(d.rows[.text]?.font.titleOfSelectedItem == "Courier")
    d.rows[.function]?.font.selectItem(withTitle: "Times")
    d.pressOK()
    d.show(on: nil)
    #expect(!d.isSimple)
    // Simple from Advanced: the Simple controls show the Advanced Text / L.C. Greek rows.
    d.modeChanged(d.simpleButton)
    #expect(d.isSimple && d.primaryFont.titleOfSelectedItem == "Courier")
    d.pressCancel()
}

/// #573: a click on the form that shows already changes nothing. Real clicks: the button changes its state first.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aClickOnTheFormThatShowsKeepsTheChanges() throws {
    let d = DefineStylesDialog(settings: freshSettings())
    d.show(on: nil)
    d.primaryFont.selectItem(withTitle: "Helvetica")
    d.greekFonts.selectItem(withTitle: "STIX Two Math")
    d.italicVariables.state = .off
    d.simpleButton.performClick(nil)
    #expect(d.isSimple && d.simpleButton.state == .on && d.advancedButton.state == .off)
    #expect(d.primaryFont.titleOfSelectedItem == "Helvetica" && d.greekFonts.titleOfSelectedItem == "STIX Two Math")
    #expect(d.italicVariables.state == .off)
    // The other form takes the values over, and a second click on it keeps its changes too.
    d.advancedButton.performClick(nil)
    #expect(!d.isSimple && d.advancedButton.state == .on && d.simpleButton.state == .off)
    let function = try #require(d.rows[.function])
    #expect(function.font.titleOfSelectedItem == "Helvetica" && !function.font.isHidden)
    function.font.selectItem(withTitle: "Courier")
    function.bold.state = .on
    d.advancedButton.performClick(nil)
    #expect(function.font.titleOfSelectedItem == "Courier" && function.bold.state == .on)
    d.simpleButton.performClick(nil)
    #expect(d.isSimple && d.primaryFont.titleOfSelectedItem == "Helvetica" && function.font.isHidden)
    d.pressCancel()
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func defineDialogsHaveAHelpButtonWithTheirHelp() throws {
    let settings = freshSettings()
    let dialogs: [DefineDialog] = [DefineStylesDialog(settings: settings), DefineSizesDialog(settings: settings),
                                   DefineSpacingDialog(settings: settings)]
    for d in dialogs {
        let help = try #require(d.helpButton, "\(d.panel.title)")
        #expect(help.bezelStyle == .helpButton)
        #expect(!d.helpText.isEmpty)
        // It does not overlap the other buttons.
        for b in [d.factoryButton, d.applyButton, d.cancelButton, d.okButton] {
            #expect(!help.frame.intersects(b!.frame), "\(d.panel.title)")
        }
        var shown: String?
        d.showHelp = { shown = $0 }
        d.helpPressed(help)
        #expect(shown == d.helpText)
    }
}
