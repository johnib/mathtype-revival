// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
@testable import EditorUI

// #248, #252, #253: Color > Other…, the Matrix dialog checkbox, alert icons.

/// Answers the alert with OK after `act` runs on it.
@MainActor
private final class Answer: WindowPresenter {
    let act: (NSAlert) -> Void
    var response = NSApplication.ModalResponse.alertFirstButtonReturn
    init(_ act: @escaping (NSAlert) -> Void) { self.act = act }
    func show(_ window: NSWindow) {}
    func releaseKeyboard(of window: NSWindow) {}
    func beginSheet(_ sheet: NSWindow, on parent: NSWindow) {}
    func showChild(_ child: NSWindow, of parent: NSWindow) {}
    func runModal(_ alert: NSAlert) -> NSApplication.ModalResponse { act(alert); return response }
}

@MainActor
private func withPresenter<T>(_ p: WindowPresenter, _ body: () -> T) -> T {
    let saved = Presentation.presenter
    Presentation.presenter = p
    defer { Presentation.presenter = saved }
    return body()
}

/// #248: the Colors panel takes no typing while the alert is modal, so the alert has its own
/// "#RRGGBB" field; and the Colors panel closes with the alert. If the user did not open that
/// panel, the dialog does not make it: it costs 13 to 49 MB. One test, because the panel stays
/// for the life of the process.
@MainActor
@Test(.noVisibleWindows) func otherColorTakesATypedHexAndClosesTheColorsPanel() throws {
    try #require(!NSColorPanel.sharedColorPanelExists, "another test made the Colors panel first")
    for response in [NSApplication.ModalResponse.alertFirstButtonReturn, .alertSecondButtonReturn] {
        let unopened = Answer { _ in }
        unopened.response = response
        _ = withPresenter(unopened) { OtherColorDialog.run(nil) }
        #expect(!NSColorPanel.sharedColorPanelExists, "the dialog made the Colors panel only to hide it")
    }
    // The test orders the shared Colors panel in, as a click on the well does: keep it off
    // every screen and invisible, so the test shows nothing (#339).
    let colors = NSColorPanel.shared
    let savedFrame = colors.frame, savedAlpha = colors.alphaValue
    colors.alphaValue = 0
    colors.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
    defer { colors.orderOut(nil); colors.setFrame(savedFrame, display: false); colors.alphaValue = savedAlpha }
    var dialog: OtherColorDialog?
    let typed = withPresenter(Answer { alert in
        dialog = OtherColorDialog.current
        NSColorPanel.shared.orderFront(nil) // as a click on the well does
        dialog?.hexField.stringValue = "FF8000"
    }) { OtherColorDialog.run(EquationColor(red: 1, green: 2, blue: 3)) }
    #expect(typed == EquationColor(red: 255, green: 128, blue: 0))
    #expect(dialog?.hexField.placeholderString == "#RRGGBB")
    #expect(!NSColorPanel.shared.isVisible, "the Colors panel closes with the alert")
    // The field starts from the color; a pick in the well shows in the field; a bad hex beeps
    // and keeps the well's color.
    let d = OtherColorDialog(start: EquationColor(red: 1, green: 2, blue: 3))
    #expect(d.hexField.stringValue == "#010203")
    d.well.color = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
    d.wellChanged(d.well)
    #expect(d.hexField.stringValue == "#0000FF")
    d.hexField.stringValue = "nope"
    #expect(d.color == EquationColor(red: 0, green: 0, blue: 255))
    // Cancel: nil, and the panel closes too.
    let p = Answer { _ in NSColorPanel.shared.orderFront(nil) }
    p.response = .alertSecondButtonReturn
    #expect(withPresenter(p) { OtherColorDialog.run(nil) } == nil)
    #expect(!NSColorPanel.shared.isVisible)
}

/// #252: "Equal column widths" fits its cell.
@MainActor
@Test(.noVisibleWindows) func matrixDialogCheckboxesAreNotCutOff() throws {
    let d = MatrixDialog(MatrixSpec(rows: 2, columns: 2))
    let grid = try #require(d.alert.accessoryView)
    grid.layoutSubtreeIfNeeded()
    for box in [d.equalColumnsCheckbox, d.equalRowsCheckbox] {
        #expect(box.frame.width >= box.fittingSize.width - 0.5, "\(box.title): \(box.frame.width) < \(box.fittingSize.width)")
        #expect(box.frame.maxX <= grid.bounds.maxX + 0.5)
    }
}

/// #253: the alerts carry the app icon, as the Matrix dialog does.
@MainActor
@Test(.noVisibleWindows) func alertsCarryTheAppIcon() {
    let icon = StatusIcon.bundleAppIcon().tiffRepresentation
    #expect(OtherColorDialog(start: nil).alert.icon?.tiffRepresentation == icon)
    #expect(AppAlert.make().icon?.tiffRepresentation == icon)
}
