// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
import MathCore
import MathLayout
@testable import EditorUI

// #234: Workspace Preferences: ruler units and the spaces color.

@MainActor
private func fresh(_ name: String = #function) -> EditorSettings {
    EditorSettings(defaults: testDefaults(name))
}

/// DL7: Ruler units inches, centimeters, points, picas. The labels count the unit.
@Test(.noVisibleWindows, .ownDefaults) func rulerUnitsHaveTheirSizeAndLabels() {
    #expect(RulerUnit.allCases.map(\.title) == ["Inches", "Centimeters", "Points", "Picas"])
    #expect(RulerUnit.inches.points == 72 && RulerUnit.picas.points == 12 && RulerUnit.points.points == 1)
    #expect(abs(RulerUnit.centimeters.points - 72 / 2.54) < 1e-9)
    // A labeled mark every inch, centimeter, 72 points, 6 picas.
    #expect(RulerUnit.inches.labelStep == 1 && RulerUnit.centimeters.labelStep == 1)
    #expect(RulerUnit.points.labelStep == 72 && RulerUnit.picas.labelStep == 6)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func rulerShowsTheUnitOfTheWorkspacePreferences() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    let ruler = try #require(c.ruler)
    #expect(ruler.units == .inches)
    // Labels: the inch ruler says 0 1 2 at 1 inch; the centimeter one 0 1 2 … at 1 cm.
    #expect(ruler.labelPositions(upTo: 3 * 72 * 2).map(\.label).prefix(3) == ["0", "1", "2"])
    var w = settings.workspacePreferences
    w.rulerUnits = .centimeters
    settings.setWorkspacePreferences(w)
    #expect(ruler.units == .centimeters)
    let cm = ruler.labelPositions(upTo: 300)
    #expect(abs((cm[1].x - cm[0].x) - 72 / 2.54 * 2) < 0.01, "1 cm at 200%")
    let d = WorkspacePreferencesDialog(settings: settings)
    d.show(on: nil)
    #expect(d.rulerUnitsPopup.titleOfSelectedItem == "Centimeters")
    d.rulerUnitsPopup.selectItem(withTitle: "Picas")
    d.pressOK()
    #expect(settings.workspacePreferences.rulerUnits == .picas && ruler.units == .picas)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func spacesColorIsAWorkspacePreference() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    #expect(settings.workspacePreferences.spacesColor == EquationColor(red: 128, green: 128, blue: 128))
    let d = WorkspacePreferencesDialog(settings: settings)
    d.show(on: nil)
    d.spacesWell.color = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
    d.pressOK()
    #expect(c.equationView.workspacePreferences.spacesColor == EquationColor(red: 0, green: 0, blue: 255))
}
