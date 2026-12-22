// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathExport
import MathLayout
@testable import EditorUI

// #505: a dialog reads a number with the decimal sign of the region, and never drops a value: with one
// that it cannot take, it stays open, marks the field and says what the field takes.

private let us = Locale(identifier: "en_US"), german = Locale(identifier: "de_DE"), arabic = Locale(identifier: "ar_EG")

/// Runs `body` when the alert shows, and answers as its buttons did. No answer (OK did not close the
/// alert): Cancel.
@MainActor
private final class Clicks: WindowPresenter {
    let body: (NSAlert) -> Void
    init(_ body: @escaping (NSAlert) -> Void) { self.body = body }
    func show(_ window: NSWindow) {}
    func releaseKeyboard(of window: NSWindow) {}
    func beginSheet(_ sheet: NSWindow, on parent: NSWindow) {}
    func showChild(_ child: NSWindow, of parent: NSWindow) {}
    func runModal(_ alert: NSAlert) -> NSApplication.ModalResponse {
        body(alert)
        return .alertSecondButtonReturn
    }
}

@MainActor
private func texts(in alert: NSAlert) -> [String] {
    func all(_ v: NSView) -> [String] { ((v as? NSTextField).map { [$0.stringValue] } ?? []) + v.subviews.flatMap(all) }
    alert.layout()
    return alert.window.contentView.map(all) ?? []
}

@MainActor
@Suite(.noVisibleWindows, .ownDefaults, .serialized) struct DialogValueTests {
    private func settings(_ name: String = #function) -> EditorSettings { EditorSettings(defaults: testDefaults(name)) }

    @Test func numbersUseTheDecimalSignOfTheRegionAndThePoint() {
        func read(_ s: String, _ l: Locale) -> Double? { FieldValue.read(s, units: ["pt"], locale: l)?.value }
        #expect(read("10,5", german) == 10.5)
        #expect(read("10.5", german) == 10.5)
        #expect(read("10.5", us) == 10.5)
        #expect(read("10,5", us) == nil, "in the U.S. a comma groups digits: 10,500")
        #expect(read(" 10.5 pt ", us) == 10.5)
        #expect(read("10.5PT", us) == 10.5)
        #expect(read("١٠٫٥", arabic) == 10.5)
        #expect(read("１２", us) == 12, "full-width digits of a Japanese keyboard")
        #expect(read(".5", us) == 0.5)
        #expect(read("-3", us) == -3)
        for bad in ["", " ", "abc", "1e3", "0x10", "1.2.3", "1 000", "1.000,5", ".", "-", "10 %", "½", "inf", "nan"] {
            #expect(read(bad, us) == nil, "\(bad)")
            #expect(read(bad, german) == nil, "\(bad)")
        }
        #expect(FieldValue.text(10.5, locale: german) == "10,5")
        #expect(FieldValue.text(1234.5, locale: german) == "1234,5")
        #expect(FieldValue.text(1e20, locale: us) == "100000000000000000000")
        for v in [12, 2.5, 0.1, 33.3333, 1000] {
            for l in [us, german, arabic] { #expect(FieldValue.read(FieldValue.text(v, locale: l), locale: l)?.value == v) }
        }
    }

    /// The status bar writes 10,5 in such a region (#297): the dialogs read that.
    @Test func theDialogsReadWhatTheStatusBarShows() {
        #expect(FieldValue.read(StatusText.format(10.5, locale: german), locale: german)?.value == 10.5)
    }

    @Test func defineSizesTakesADecimalComma() {
        FieldValue.$testLocale.withValue(german) {
            let s = settings(), d = DefineSizesDialog(settings: s)
            d.show(on: nil)
            d.fields[.full]!.stringValue = "10,5"
            d.fields[.sub]!.stringValue = "62,5 %"
            d.pressOK()
            #expect(s.sizes.fullPoints == 10.5 && s.sizes.percent[.sub] == 62.5)
            d.show(on: nil)
            #expect(d.fields[.full]!.stringValue == "10,5")
            d.pressCancel()
        }
    }

    @Test(arguments: ["abc", "", "0", "-3", "0.5", "1000.5", "99999999999999999999", "12 %"])
    func defineSizesStaysOpenWithABadValue(_ bad: String) {
        let s = settings(), d = DefineSizesDialog(settings: s)
        var closed = false, applied = 0
        d.onClose = { closed = true }
        d.onApplied = { applied += 1 }
        d.show(on: nil)
        let f = d.fields[.full]!
        f.stringValue = bad
        d.fields[.user1]!.stringValue = "80"
        d.pressOK()
        d.applyPressed(nil)
        #expect(!closed && applied == 0)
        #expect(s.sizes == SizeTable(), "nothing is taken, also not the good values")
        #expect(d.messageLabel.stringValue == "Full: type a number from 1 to 1000 pt.")
        #expect(FieldMark.isMarked(f) && f.currentEditor() != nil)
        // The mark goes when the user types, and the good value is taken.
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: f)
        #expect(d.messageLabel.stringValue.isEmpty && !FieldMark.isMarked(f))
        f.stringValue = "18"
        d.pressOK()
        #expect(closed && s.sizes.fullPoints == 18 && s.sizes.percent[.user1] == 80)
    }

    @Test(arguments: ["abc", "", "-1", "10001"]) func defineSpacingStaysOpenWithABadValue(_ bad: String) {
        let s = settings(), d = DefineSpacingDialog(settings: s)
        var closed = false
        d.onClose = { closed = true }
        d.show(on: nil)
        let f = d.fields[.horizontalFenceGap]!, first = d.fields[.fractionGap]!
        f.stringValue = bad
        first.stringValue = bad
        d.pressOK()
        #expect(!closed && s.spacing == EditorSettings.factorySpacing)
        #expect(d.messageLabel.stringValue == "Fraction gap: type a number from 0 to 10000 %.")
        #expect(FieldMark.isMarked(first) && !FieldMark.isMarked(f), "the first bad row")
        first.stringValue = "9"
        d.pressOK()
        #expect(FieldMark.isMarked(f) && !FieldMark.isMarked(first))
        #expect(!f.visibleRect.isEmpty, "the list scrolls to the row")
        d.pressFactorySettings()
        #expect(!FieldMark.isMarked(f) && d.messageLabel.stringValue.isEmpty)
        d.pressOK()
        #expect(closed)
    }

    @Test func otherSizeAndOtherZoomTakeADecimalCommaAndSayTheirLimits() {
        FieldValue.$testLocale.withValue(german) {
            let size = OtherSizeDialog(settings: settings()), zoom = OtherZoomDialog(settings: settings("zoom"))
            var points: Double?, scale: CGFloat?
            size.onChoose = { points = $0 }
            zoom.onChoose = { scale = $0 }
            size.field.stringValue = "0,5"
            size.pressOK()
            #expect(points == nil && size.messageLabel.stringValue == "Size: type a number from 1 to 1000 pt.")
            size.field.stringValue = "10,5"
            size.pressOK()
            #expect(points == 10.5)
            zoom.field.stringValue = "900"
            zoom.pressOK()
            #expect(scale == nil && zoom.messageLabel.stringValue == "Zoom: type a number from 25 to 800 %.")
            zoom.field.stringValue = "62,5"
            zoom.pressOK()
            #expect(scale == 0.625)
        }
    }

    /// The message fits in the dialog, on its own line.
    @Test func theMessageHasItsOwnLine() {
        for d in [DefineSizesDialog(settings: settings()), DefineSpacingDialog(settings: settings()),
                  OtherSizeDialog(settings: settings()), OtherZoomDialog(settings: settings()),
                  FunctionsRecognizedDialog(settings: settings())] as [DefineDialog] {
            let content = d.panel.contentView!
            #expect(content.bounds.contains(d.messageLabel.frame))
            for v in content.subviews where v !== d.messageLabel && !v.isHidden {
                #expect(!v.frame.insetBy(dx: 0, dy: 1).intersects(d.messageLabel.frame), "\(d.panel.title): \(v)")
            }
        }
    }

    // MARK: Alerts

    @Test func aMatrixSizeThatIsNotPossibleKeepsTheDialogOpen() throws {
        let saved = Presentation.presenter
        defer { Presentation.presenter = saved }
        for (rows, columns, message) in [("40", "2", "Rows: type a whole number from 1 to 32."), ("2,5", "2", "Rows: type a whole number from 1 to 32."),
                                         ("2", "", "Columns: type a whole number from 1 to 32.")] {
            let d = MatrixDialog(MatrixSpec(rows: 2, columns: 2))
            let text = d.alert.informativeText
            d.rowsField.stringValue = rows
            d.columnsField.stringValue = columns
            d.alert.buttons[0].performClick(nil)
            #expect(d.alert.informativeText == message)
            #expect(texts(in: d.alert).contains(message), "the alert shows it")
            let bad = message.hasPrefix("Rows") ? d.rowsField : d.columnsField
            #expect(FieldMark.isMarked(bad))
            NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: bad)
            #expect(d.alert.informativeText == text && !FieldMark.isMarked(bad))
        }
        // The variable-size row and column.
        var said: String?
        Presentation.presenter = Clicks { alert in
            (alert.accessoryView as? NSTextField)?.stringValue = "0"
            alert.buttons[0].performClick(nil)
            said = alert.informativeText
        }
        _ = MatrixDialog.runVector(row: true, length: 3)
        #expect(said == "Columns: type a whole number from 1 to 32.")
    }

    @Test func lineSpacingReadsACommaAndAUnitAndSaysItsLimits() {
        FieldValue.$testLocale.withValue(german) {
            let d = LineSpacingDialog(percent: 150, fullPoints: 12)
            d.valueField.stringValue = "162,5"
            #expect(d.percent == 162.5)
            d.valueField.stringValue = "24 pt"
            #expect(d.percent == 200, "the unit in the field counts, not the one in the popup")
            for bad in ["0", "abc", "", "10001", "2 km"] {
                d.valueField.stringValue = bad
                #expect(d.percent == nil)
                d.alert.buttons[0].performClick(nil)
                #expect(d.alert.informativeText == "Line spacing: type a number from 1 to 10000 %.", "\(bad)")
                #expect(FieldMark.isMarked(d.valueField))
            }
            d.unitPopup.selectItem(withTitle: "pt")
            d.alert.buttons[0].performClick(nil)
            #expect(d.alert.informativeText == "Line spacing: type a number from 0,12 to 1200 pt.")
            // The limits that it says are good values, in each unit and size.
            for full in [12.0, 10, 7.3, 1000] {
                let d = LineSpacingDialog(percent: 150, fullPoints: full)
                for (unit, _) in LineSpacingDialog.units {
                    d.unitPopup.selectItem(withTitle: unit)
                    d.valueField.stringValue = ""
                    d.alert.buttons[0].performClick(nil)
                    let words = d.alert.informativeText.split(separator: " ")
                    for limit in [words[words.firstIndex(of: "from")! + 1], words[words.firstIndex(of: "to")! + 1]] {
                        d.valueField.stringValue = String(limit)
                        #expect(d.percent != nil, "\(d.alert.informativeText) Full \(full)")
                    }
                }
            }
        }
    }

    @Test func aColorThatIsNotHexKeepsTheDialogOpen() {
        let d = OtherColorDialog(start: nil)
        d.hexField.stringValue = "nope"
        d.alert.buttons[0].performClick(nil)
        #expect(d.alert.informativeText.hasPrefix("Type the color as #RRGGBB"))
        #expect(FieldMark.isMarked(d.hexField))
    }

    /// With good values the button does what NSAlert gave it: the check hands the click on.
    @Test func okWithGoodValuesIsTheOKOfTheAlert() {
        let d = MatrixDialog(MatrixSpec(rows: 2, columns: 2))
        d.alert.layout()
        #expect(d.alert.buttons[0].target is AlertCheck, "the alert keeps the check after its layout")
        d.rowsField.stringValue = "3"
        d.alert.buttons[0].performClick(nil)
        #expect(d.alert.informativeText == "Rows and columns (1–32).")
        #expect(d.spec?.rows == 3)
    }

    // MARK: Functions Recognized

    @Test func okTakesTheNameThatIsStillInTheField() {
        let s = settings(), d = FunctionsRecognizedDialog(settings: s)
        var closed = false
        d.onClose = { closed = true }
        d.show(on: nil)
        for bad in ["log2", "γδ", String(repeating: "a", count: 16)] {
            d.newField.stringValue = bad
            d.pressOK()
            #expect(!closed && d.messageLabel.stringValue.hasPrefix("New function: type 1 to 15 Latin letters"), "\(bad)")
        }
        d.newField.stringValue = "erf"
        d.pressOK()
        #expect(closed && s.functionNames.contains("erf"))
    }

    // MARK: Limits

    /// What Define Sizes takes comes back with the equation and from a preferences file.
    @Test(arguments: [(1.0, 1.0, 0.1), (1000, 1000, 100), (10.5, 58, 2)])
    func sizesOfTheDialogComeBack(_ full: Double, _ percent: Double, _ step: Double) throws {
        let s = settings(), d = DefineSizesDialog(settings: s)
        d.show(on: nil)
        d.forNewEquationsBox?.state = .off
        d.fields[.full]!.stringValue = FieldValue.text(full)
        d.fields[.sub]!.stringValue = FieldValue.text(percent)
        d.incrementField.stringValue = FieldValue.text(step)
        d.pressOK()
        #expect(s.sizes.fullPoints == full && s.sizes.percent[.sub] == percent && s.sizes.increment == step)
        var e = Equation(root: Slot(text: "x"))
        e.sizes = try #require(s.equationSizes)
        #expect(try EquationCodec.decode(EquationCodec.encode(e)).sizes == e.sizes)
        let other = settings("file")
        try other.loadPreferencesFile(s.preferencesFileData())
        #expect(other.sizes == s.sizes)
    }

    @Test(arguments: [0.0, 10_000]) func spacingOfTheDialogComesBack(_ v: Double) throws {
        let s = settings(), d = DefineSpacingDialog(settings: s)
        d.show(on: nil)
        d.forNewEquationsBox?.state = .off
        d.fields[.limitHeight]!.stringValue = FieldValue.text(v)
        d.pressOK()
        var e = Equation(root: Slot(text: "x"))
        e.spacing = try #require(s.equationSpacing)
        #expect(try EquationCodec.decode(EquationCodec.encode(e)).spacing?["limitHeight"] == v)
        let other = settings("file")
        try other.loadPreferencesFile(s.preferencesFileData())
        #expect(other.spacing[.limitHeight] == v)
    }
}
