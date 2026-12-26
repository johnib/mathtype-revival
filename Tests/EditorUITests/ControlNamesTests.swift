// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
@testable import EditorUI

// #570: VoiceOver reads a name for each control of each dialog. A new dialog goes into `DialogsWithNames`: the last two
// tests fail until it is there.

/// The dialogs of the app, by title.
@MainActor
private enum DialogsWithNames {
    static func defineDialogs(_ s: EditorSettings) -> [DefineDialog] {
        [DefineStylesDialog(settings: s), DefineSizesDialog(settings: s), DefineSpacingDialog(settings: s),
         OtherStyleDialog(settings: s), OtherSizeDialog(settings: s), OtherZoomDialog(settings: s),
         FunctionsRecognizedDialog(settings: s), CutCopyPreferencesDialog(settings: s), WorkspacePreferencesDialog(settings: s),
         EditColorMenuDialog(settings: s), CustomizeKeyboardDialog(settings: s)]
    }

    /// The dialogs that are an alert: each one is shown, off the screen, and its window is taken.
    static func alerts() -> [(String, NSView)] {
        let system = SystemSupportEnvironment(activate: {})
        let show: [(String, () -> Void)] = [
            ("Matrix", { _ = MatrixDialog.run(MatrixSpec(rows: 2, columns: 2)) }),
            ("Row", { _ = MatrixDialog.runVector(row: true, length: 3) }),
            ("Column", { _ = MatrixDialog.runVector(row: false, length: 3) }),
            ("Line Spacing", { _ = LineSpacingDialog.run(percent: 150, fullPoints: 12) }),
            ("Fence Alignment", { _ = FenceAlignmentDialog.run(current: .axis, defaults: FenceDefaults()) }),
            ("Color > Other", { _ = OtherColorDialog.run(nil) }),
            ("New color", { _ = EditColorMenuDialog.runPrompt(MenuColor(name: "Red", color: .black)) }),
            ("Copy Diagnostics", { _ = system.preview("text") }),
            ("Report a Bug", { _ = system.reportForm(ReportForm(whatHappened: "", email: "", diagnostics: ""), problem: nil) }),
        ]
        return show.compactMap { name, run in
            let before = NoVisibleWindows.presenter.alerts.count
            run()
            guard let alert = NoVisibleWindows.presenter.alerts.dropFirst(before).first else { return nil }
            alert.layout()
            return alert.window.contentView.map { (name, $0) }
        }
    }

    private final class NoBackend: PrivacyBackend {
        var consentGiven = false
        var hardOffText: String?
        func setConsent(_ allowed: Bool) async {}
        func resetInstallID() async {}
        func dataSent() async -> (sent: [Data], queued: [Data]) { ([], []) }
    }

    static func windows() -> [NSWindow] {
        [ConsentWindow(appName: "App").window, PrivacyDialog(backend: NoBackend()).window, DataSentViewer(sent: [], queued: []).window]
    }

    /// Where the sources make a dialog that is not a `DefineDialog`: the number of accessory views and windows by file.
    static let inTheSources = [
        // Matrix, row and column; the editor's Color alerts; Line Spacing and Fence Alignment; the two support forms.
        "EditorUI/MatrixDialog.swift": 2, "EditorUI/ColorMenu.swift": 2, "EditorUI/FormatDialogs.swift": 2,
        "EditorUI/Support.swift": 2, "EditorUI/Settings/PrivacyConsent.swift": 3,
        // `DefineDialog` itself, the editor, and the Help window with its web page.
        "EditorUI/Settings/DefineDialogs.swift": 1, "EditorUI/EditorWindowController.swift": 1, "EditorUI/Guide.swift": 1,
        // The steps to allow Pages: only text.
        "EditorUI/PagesPermission.swift": 1,
        // The checkbox of the welcome, which has a title.
        "MathTypeRevival/AppDelegate.swift": 1,
    ]
}

/// The controls in `view` for which VoiceOver has no name, and the names of the others. Hidden ones too: the other form of
/// Define Styles is hidden.
@MainActor
private func names(in view: NSView) -> (named: [String], unnamed: [String]) {
    var named: [String] = [], unnamed: [String] = []
    func look(_ v: NSView) {
        let isOwn = String(reflecting: type(of: v)).hasPrefix("EditorUI.")
        let takesInput: Bool = switch v {
        case is NSScroller, is NSScrollView: false
        case let t as NSTextField: t.isEditable
        case is NSControl, is NSTextView: true
        // A view of our own that takes the mouse or the keyboard.
        default: isOwn && (v.acceptsFirstResponder || type(of: v).instanceMethod(for: #selector(NSView.mouseDown(with:)))
                           != NSView.instanceMethod(for: #selector(NSView.mouseDown(with:))))
        }
        if takesInput {
            // What VoiceOver gets: for a field and a popup this is the cell, which does not have the label of its view.
            let element = NSAccessibility.unignoredDescendant(of: v) as? any NSAccessibilityProtocol
            let name = element?.accessibilityLabel() ?? "", role = element?.accessibilityRole()
            if name.isEmpty || role == nil || role == .unknown || isOwn && !v.isAccessibilityElement() {
                unnamed.append("\(type(of: v)) \(v.accessibilityIdentifier())")
            } else {
                named.append(name)
            }
        }
        v.subviews.forEach(look)
    }
    look(view)
    return (named, unnamed)
}

@MainActor
@Suite(.noVisibleWindows, .ownDefaults) struct ControlNamesTests {
    @Test func eachControlOfEachDialogHasAName() throws {
        let settings = EditorSettings(defaults: testDefaults(#function))
        var dialogs = DialogsWithNames.alerts()
        #expect(dialogs.count == 9)
        for d in DialogsWithNames.defineDialogs(settings) {
            d.show(on: nil)
            dialogs.append((d.panel.title, try #require(d.panel.contentView)))
        }
        for w in DialogsWithNames.windows() { dialogs.append((w.title, try #require(w.contentView))) }
        for (title, view) in dialogs {
            let found = names(in: view)
            #expect(found.unnamed.isEmpty, "\(title)")
            #expect(!found.named.isEmpty, "\(title)")
            #expect(Set(found.named).count == found.named.count, "\(title): two controls with the same name: \(found.named)")
        }
    }

    @Test func eachControlOfTheEditorHasAName() throws {
        let c = EditorWindowController(settings: EditorSettings(defaults: testDefaults(#function)))
        let found = names(in: try #require(c.window?.contentView))
        #expect(found.unnamed.isEmpty)
        #expect(found.named.contains("Equation"))
    }

    /// The names are the texts of the labels, with the unit.
    @Test func theNamesAreTheLabelsWithTheUnit() throws {
        let s = EditorSettings(defaults: testDefaults(#function))
        let sizes = DefineSizesDialog(settings: s)
        #expect(sizes.fields[.full]?.cell?.accessibilityLabel() == "Full, points")
        #expect(sizes.fields[.full]?.accessibilityLabel() == "Full, points")
        #expect(sizes.fields[.sub]?.accessibilityLabel() == "Subscript/Superscript, percent")
        #expect(DefineSpacingDialog(settings: s).fields[.lineSpacing]?.accessibilityLabel() == "Line spacing, percent")
        let styles = DefineStylesDialog(settings: s)
        #expect(styles.rows[.function]?.bold.accessibilityLabel() == "Function, bold")
        #expect(styles.primaryFont.accessibilityLabel() == "Primary font")
        #expect(MatrixDialog(MatrixSpec(rows: 1, columns: 1)).rowsField.accessibilityLabel() == "Rows")
        #expect(WorkspacePreferencesDialog(settings: s).selectionWell.accessibilityLabel() == "Selection color")
    }

    @Test func theKeyFieldOfCustomizeKeyboardReadsItsKeys() {
        let d = CustomizeKeyboardDialog(settings: EditorSettings(defaults: testDefaults(#function))), f = d.shortcutField
        d.show(on: nil)
        #expect(f.isAccessibilityElement() && f.accessibilityRole() == .textField)
        #expect(f.accessibilityLabel() == "Enter new shortcut key(s)")
        #expect(f.accessibilityValue() as? String == "" && f.accessibilityPlaceholderValue() == "Press the new keys")
        f.keyDown(with: Keys.letter("t", .command))
        f.keyDown(with: Keys.arrow(KeyCodes.leftArrow, .shift))
        #expect(f.accessibilityValue() as? String == "Command T, Shift Left Arrow")
        // VoiceOver puts the keyboard there.
        d.panel.makeFirstResponder(nil)
        #expect(!f.isAccessibilityFocused())
        f.setAccessibilityFocused(true)
        #expect(f.isAccessibilityFocused() && d.panel.firstResponder === f)
    }

    @Test func thePartitionLinesReadAsWords() {
        let d = MatrixDialog(MatrixSpec(rows: 3, columns: 2, columnLines: [.solid], rowLines: [.none, .dashed]))
        #expect(d.linesPreview.accessibilityValue() as? String == "after column 1 solid, after row 2 dashed")
        d.clearLinesButton.performClick(nil)
        #expect(d.linesPreview.accessibilityValue() as? String == "none")
    }

    // MARK: No dialog is forgotten

    /// The Swift files of the app, by path.
    private func sources() throws -> [String: String] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources")
        var out: [String: String] = [:]
        for module in ["EditorUI", "MathTypeRevival"] {
            let files = FileManager.default.enumerator(atPath: root.appending(path: module).path)
            for case let file as String in try #require(files) where file.hasSuffix(".swift") {
                out["\(module)/\(file)"] = try String(contentsOf: root.appending(path: module).appending(path: file), encoding: .utf8)
            }
        }
        return out
    }

    @Test func eachDefineDialogIsInTheList() throws {
        let inSources = try sources().values.flatMap { $0.matches(of: /class (\w+): DefineDialog/).map { String($0.1) } }
        let listed = DialogsWithNames.defineDialogs(EditorSettings(defaults: testDefaults(#function))).map { String(describing: type(of: $0)) }
        #expect(Set(inSources) == Set(listed), "add the new dialog to DialogsWithNames.defineDialogs")
    }

    @Test func eachOtherDialogIsInTheList() throws {
        let found = try sources().mapValues { $0.matches(of: /accessoryView = |(= NSPanel|= NSWindow|= DialogPanel)\(contentRect/).count }.filter { $0.value > 0 }
        #expect(found == DialogsWithNames.inTheSources, "add the new dialog to DialogsWithNames, and its file to inTheSources")
    }
}
