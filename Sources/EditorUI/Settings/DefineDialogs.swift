// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathLayout

/// Base for the Define Styles / Sizes / Spacing dialogs: a panel with rows and
/// the buttons Factory Settings, Apply, Cancel, OK (docs/reference/mathtype6-mac-ui.md
/// section 6). Define Styles / Sizes / Spacing open as a panel beside the editor window, so
/// the equation stays in view to see Apply (#159); the Other dialogs are sheets. Values go to
/// `EditorSettings` on Apply and OK, and to user defaults (new equations) when the "Use for
/// new equations" box is on.
@MainActor
public class DefineDialog: NSObject {
    public let panel: NSPanel
    public let settings: EditorSettings
    /// Called when the dialog closes (OK or Cancel).
    public var onClose: (() -> Void)?
    public private(set) var okButton: NSButton!
    public private(set) var cancelButton: NSButton!
    public private(set) var applyButton: NSButton!
    public private(set) var factoryButton: NSButton!
    /// "Use for new equations" (Define dialogs only; on by default).
    public private(set) var forNewEquationsBox: NSButton?
    /// Help (Define dialogs only, #221): the Mac round "?" button. It shows `helpText`.
    public private(set) var helpButton: NSButton?
    /// What Help shows: what the dialog does in this app (subclasses set it).
    public var helpText: String { "" }
    /// Shows the help text. Tests replace it; the default is an alert over the panel.
    public var showHelp: (String) -> Void = { text in
        let alert = AppAlert.editorDialog()
        alert.messageText = "Help"
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        _ = Presentation.presenter.runModal(alert)
    }
    /// False: a panel of its own beside the editor window, not a sheet over it.
    public let presentsAsSheet: Bool

    static let rowHeight: CGFloat = 24
    static let buttonBar: CGFloat = 48

    /// Narrowest panel where Factory Settings does not run into Apply.
    static let minimumWidth: CGFloat = 440

    static let checkboxRow: CGFloat = 26
    static let newEquationsTitle = "Use for new equations"
    static let messageRow: CGFloat = 20

    /// Says why OK or Apply did not take a value (#505); in dialogs with a text field.
    public let messageLabel = NSTextField(labelWithString: "")
    private var mark: FieldMark!

    /// `defines`: a Define dialog (a panel with "Use for new equations"), else an Other dialog (a sheet).
    /// `hasFields`: room for `messageLabel`.
    init(title: String, settings: EditorSettings, contentHeight: CGFloat, width: CGFloat = minimumWidth,
         defines: Bool = false, hasFields: Bool = false) {
        let width = max(width, Self.minimumWidth)
        self.settings = settings
        presentsAsSheet = !defines
        let bar = Self.buttonBar + (hasFields ? Self.messageRow : 0)
        let height = contentHeight + bar + 16 + (defines ? Self.checkboxRow : 0)
        panel = DialogPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                        styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = title
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .aqua)
        super.init()
        let content = panel.contentView!
        mark = FieldMark { [weak self] in self?.messageLabel.stringValue = $0 ?? "" }
        if hasFields {
            messageLabel.font = .systemFont(ofSize: 11)
            messageLabel.textColor = .systemRed
            messageLabel.lineBreakMode = .byTruncatingTail
            messageLabel.frame = NSRect(x: 18, y: Self.buttonBar, width: width - 36, height: 16)
            messageLabel.setAccessibilityIdentifier("dialog.message")
            content.addSubview(messageLabel)
        }
        factoryButton = button("Factory Settings", #selector(factoryPressed(_:)), x: 16, width: 130)
        let right = width - 16
        okButton = button("OK", #selector(okPressed(_:)), x: right - 80, width: 80)
        okButton.keyEquivalent = "\r"
        cancelButton = button("Cancel", #selector(cancelPressed(_:)), x: right - 166, width: 80)
        cancelButton.keyEquivalent = "\u{1b}"
        applyButton = button("Apply", #selector(applyPressed(_:)), x: right - 252, width: 80)
        [factoryButton, okButton, cancelButton, applyButton].forEach { content.addSubview($0) }
        if defines {
            let box = NSButton(checkboxWithTitle: Self.newEquationsTitle, target: nil, action: nil)
            box.state = .on
            box.frame = NSRect(x: 18, y: bar + 2, width: 220, height: 18)
            box.setAccessibilityIdentifier("define.useForNewEquations")
            content.addSubview(box)
            forNewEquationsBox = box
            // 6.x: OK, Cancel, Help, Apply, Factory settings. The Mac help button sits between
            // Factory Settings and Apply.
            let help = NSButton(title: "", target: self, action: #selector(helpPressed(_:)))
            help.bezelStyle = .helpButton
            help.frame = NSRect(x: 150, y: 16, width: 21, height: 21)
            help.setAccessibilityName("Help")
            content.addSubview(help)
            helpButton = help
        }
    }

    @objc func helpPressed(_ sender: Any?) { showHelp(helpText) }

    /// The "Use for new equations" box is on (always true for a dialog without it).
    public var forNewEquations: Bool { forNewEquationsBox?.state != .off }

    private func button(_ title: String, _ action: Selector, x: CGFloat, width: CGFloat) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .push
        b.frame = NSRect(x: x, y: 12, width: width, height: 30)
        return b
    }

    /// Top of the row area, in panel content coordinates.
    var top: CGFloat { panel.contentView!.bounds.height - 12 }

    func label(_ text: String, frame: NSRect, bold: Bool = false) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = bold ? .boldSystemFont(ofSize: 12) : .systemFont(ofSize: 12)
        l.frame = frame
        panel.contentView!.addSubview(l)
        return l
    }

    /// `name`, `unit`: the texts of the labels beside it.
    func numberField(frame: NSRect, identifier: String, name: String, unit: String) -> NSTextField {
        let f = NSTextField(frame: frame)
        f.alignment = .right
        f.font = .systemFont(ofSize: 12)
        f.setAccessibilityIdentifier(identifier)
        f.setAccessibilityName(name, unit: unit)
        panel.contentView!.addSubview(f)
        return f
    }

    // MARK: Subclass hooks

    /// Shows the settings values in the fields.
    func fill() {}
    /// Shows the factory values in the fields (saved on Apply / OK).
    func fillFactory() {}
    /// Writes the fields to the settings.
    public func apply() {}
    /// The first field whose value OK or Apply cannot take (nil: all good).
    func problem() -> FieldProblem? { nil }

    // MARK: Buttons

    @objc func factoryPressed(_ sender: Any?) {
        mark.clear()
        fillFactory()
    }
    /// After OK or Apply took the values (#322: the change is counted, not its values).
    public var onApplied: (() -> Void)?

    @objc func applyPressed(_ sender: Any?) {
        if accepted(problem()) {
            apply()
            onApplied?()
        }
    }
    @objc func okPressed(_ sender: Any?) {
        guard accepted(problem()) else { return }
        apply()
        onApplied?()
        close()
    }

    /// A bad value: beep, and the dialog stays open with that field marked and selected (#93, #505).
    func accepted(_ problem: FieldProblem?) -> Bool {
        mark.clear()
        guard let p = problem else { return true }
        mark.show(p)
        return false
    }
    @objc func cancelPressed(_ sender: Any?) { close() }

    /// For a dialog that keeps each change at once: only Close, which Esc presses too.
    func hideCancel() {
        cancelButton.isHidden = true
        (panel as? DialogPanel)?.onEscape = { [weak self] in self?.cancelPressed(nil) }
    }

    public func pressFactorySettings() { factoryPressed(nil) }
    public func pressOK() { okPressed(nil) }
    public func pressCancel() { cancelPressed(nil) }

    /// Opens the dialog: a sheet on `window`, or for a Define dialog a panel beside it, so the
    /// equation shows the effect of Apply. With no window, a centered panel.
    /// `toolbarHeight`: the height of the editor's top part (title bar and toolbar) that the
    /// panel keeps clear when it must cover some of the editor (#451).
    public func show(on window: NSWindow?, toolbarHeight: CGFloat = 0) {
        mark.clear()
        fill()
        if let window, presentsAsSheet {
            Presentation.presenter.beginSheet(panel, on: window)
            return
        }
        if let window {
            panel.setFrameOrigin(Self.origin(for: panel.frame.size, beside: window.frame, in: Self.screenFrame(window),
                                             toolbarHeight: toolbarHeight))
            followLevel(of: window)
        } else {
            panel.center()
        }
        Presentation.presenter.show(panel)
    }

    /// Beside a floating, non-activating editor (Fast Insert, #144) the panel takes the keyboard
    /// the same way and stays at the editor's level; it does not hide while the host app is in front.
    private func followLevel(of window: NSWindow) {
        panel.level = window.level
        guard window.styleMask.contains(.nonactivatingPanel) else { return }
        panel.styleMask.insert(.nonactivatingPanel)
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isFloatingPanel = true
    }

    /// The visible frame of the screen `window` is on (tests set a screen of their own, #448).
    nonisolated(unsafe) static var screenFrame: @MainActor (NSWindow) -> NSRect? = { $0.screen?.visibleFrame }

    /// Where a panel of `size` goes so it does not cover `editor`: to its right, else to its
    /// left, else below it, else above; top aligned with the editor when beside it.
    /// With no free room (a small screen, #451): at a screen corner or edge, where it covers
    /// the least of the editor, and never its top `toolbarHeight` (title bar and palettes) when
    /// another place avoids it.
    nonisolated static func origin(for size: NSSize, beside editor: NSRect, in screen: NSRect?, gap: CGFloat = 8,
                                   toolbarHeight: CGFloat = 0) -> NSPoint {
        let s = screen ?? NSRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6)
        let y = min(max(editor.maxY - size.height, s.minY), s.maxY - size.height)
        if editor.maxX + gap + size.width <= s.maxX { return NSPoint(x: editor.maxX + gap, y: y) }
        if editor.minX - gap - size.width >= s.minX { return NSPoint(x: editor.minX - gap - size.width, y: y) }
        let x = min(max(editor.minX, s.minX), s.maxX - size.width)
        if editor.minY - gap - size.height >= s.minY { return NSPoint(x: x, y: editor.minY - gap - size.height) }
        if editor.maxY + gap + size.height <= s.maxY { return NSPoint(x: x, y: editor.maxY + gap) }
        // No free room: the screen's corners and the middles of its edges.
        let xs = [s.minX, s.maxX - size.width, min(max(editor.midX - size.width / 2, s.minX), s.maxX - size.width)]
        let ys = [s.minY, s.maxY - size.height, y]
        let toolbar = NSRect(x: editor.minX, y: editor.maxY - toolbarHeight, width: editor.width, height: toolbarHeight)
        func covered(_ p: NSPoint) -> CGFloat {
            let r = NSRect(origin: p, size: size).intersection(editor)
            return r.isNull ? 0 : r.width * r.height
        }
        let candidates = xs.flatMap { cx in ys.map { NSPoint(x: cx, y: $0) } }
        let clear = candidates.filter { toolbarHeight <= 0 || !NSRect(origin: $0, size: size).intersects(toolbar) }
        let pool = clear.isEmpty ? candidates : clear
        return pool.min { covered($0) < covered($1) } ?? NSPoint(x: x, y: y)
    }

    func close() {
        ColorsPanel.close(for: panel.contentView)
        if let parent = panel.sheetParent { parent.endSheet(panel) } else { panel.orderOut(nil) }
        onClose?()
    }
}

/// Esc presses the Cancel button of a dialog. In a dialog that has none, it does `onEscape` (#638). AppKit asks here when no
/// view took the key: a field that records keys gets it first.
private final class DialogPanel: NSPanel {
    var onEscape: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard let onEscape, event.type == .keyDown, event.keyCode == KeyCodes.escape,
              event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        onEscape()
        return true
    }
}

extension NSView {
    /// The name that VoiceOver reads for a control: the text of the label of its row, and the unit after it (#570). Without
    /// it, VoiceOver has only the value, such as "12". `ControlNamesTests` finds a control with no name.
    func setAccessibilityName(_ label: String, unit: String = "") {
        let name = label.hasSuffix(":") ? String(label.dropLast()) : label
        let words = ["pt": "points", "%": "percent"]
        let full = unit.isEmpty ? name : "\(name), \(words[unit] ?? unit)"
        setAccessibilityLabel(full)
        // VoiceOver gets the cell of a field or a popup, and AppKit does not give it the label of the view.
        (self as? NSControl)?.cell?.setAccessibilityLabel(full)
    }
}

// MARK: Define Sizes

/// Size > Define...: Full in points, the other sizes in percent of Full, and the
/// Smaller/Larger increment in points.
@MainActor
public final class DefineSizesDialog: DefineDialog {
    public static let rows: [(SizeRole?, String, String)] = [
        (.full, "Full", "pt"), (.sub, "Subscript/Superscript", "%"), (.subSub, "Sub-Subscript/Superscript", "%"),
        (.symbol, "Symbol", "%"), (.subSymbol, "Sub-symbol", "%"), (.user1, "User 1", "%"), (.user2, "User 2", "%"),
        (nil, "Smaller/Larger increment", "pt"),
    ]

    public private(set) var fields: [SizeRole: NSTextField] = [:]
    public private(set) var incrementField: NSTextField!

    public init(settings: EditorSettings) {
        super.init(title: "Define Sizes", settings: settings, contentHeight: CGFloat(Self.rows.count) * Self.rowHeight,
                   width: 380, defines: true, hasFields: true)
        for (i, (role, name, unit)) in Self.rows.enumerated() {
            let y = top - CGFloat(i + 1) * Self.rowHeight
            _ = label(name, frame: NSRect(x: 20, y: y + 3, width: 200, height: 18))
            let f = numberField(frame: NSRect(x: 230, y: y, width: 70, height: 22), identifier: "size.\(role?.rawValue ?? "increment")",
                                name: name, unit: unit)
            _ = label(unit, frame: NSRect(x: 306, y: y + 3, width: 30, height: 18))
            if let role { fields[role] = f } else { incrementField = f }
        }
    }

    public override var helpText: String {
        "Sets the point size of Full and the other sizes in percent of Full. Templates use them: "
            + "scripts and limits are Subscript, and below that Sub-Subscript; big operators are Symbol. "
            + "Smaller / Larger (Cmd+< and Cmd+>) step by the increment. Apply shows the change in the "
            + "equation; with \"Use for new equations\" on, new equations get it too."
    }

    func show(_ t: SizeTable) {
        for (role, f) in fields {
            f.stringValue = FieldValue.text(role == .full ? t.fullPoints : (t.percent[role] ?? 100))
        }
        incrementField.stringValue = FieldValue.text(t.increment)
    }

    override func fill() { show(settings.sizes) }
    override func fillFactory() { show(EditorSettings.factorySizes) }

    private var values: [(rule: NumberRule, field: NSTextField, role: SizeRole?)] {
        Self.rows.compactMap { role, name, unit in
            let range = role == .full ? SizeDefinition.fullRange : role == nil ? SizeDefinition.incrementRange : SizeDefinition.percentRange
            return (role.map { fields[$0] } ?? incrementField).map { (NumberRule(name: name, range: range, unit: unit), $0, role) }
        }
    }

    override func problem() -> FieldProblem? { values.lazy.compactMap { $0.rule.problem($0.field) }.first }

    public override func apply() {
        var t = settings.sizes
        for (rule, field, role) in values {
            guard let v = rule.value(field) else { continue }
            if let role { if role == .full { t.fullPoints = v } else { t.percent[role] = v } } else { t.increment = v }
        }
        settings.setSizes(t, forNewEquations: forNewEquations)
    }
}

// MARK: Define Spacing

/// Format > Define Spacing...: the 30 dimensions, in percent.
@MainActor
public final class DefineSpacingDialog: DefineDialog {
    public private(set) var fields: [SpacingDimension: NSTextField] = [:]
    static let spacingRow: CGFloat = 22
    static let visibleRows = 15

    public init(settings: EditorSettings) {
        let rows = SpacingDimension.allCases.count
        super.init(title: "Define Spacing", settings: settings,
                   contentHeight: CGFloat(Self.visibleRows) * Self.spacingRow + 4, width: 400, defines: true, hasFields: true)
        // A scrolling list of rows: label, value, unit.
        let docHeight = CGFloat(rows) * Self.spacingRow
        let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: 350, height: docHeight))
        for (i, dim) in SpacingDimension.allCases.enumerated() {
            let y = CGFloat(i) * Self.spacingRow
            // Rows with no layout meaning here say so (#157).
            let l = NSTextField(labelWithString: Spacing.unusedDimensions.contains(dim) ? "\(dim.label) (not used)" : dim.label)
            l.font = .systemFont(ofSize: 12)
            l.frame = NSRect(x: 8, y: y + 2, width: 230, height: 18)
            let f = NSTextField(frame: NSRect(x: 244, y: y, width: 64, height: 21))
            f.alignment = .right
            f.font = .systemFont(ofSize: 12)
            f.setAccessibilityIdentifier("spacing.\(dim.rawValue)")
            f.setAccessibilityName(l.stringValue, unit: "%")
            let u = NSTextField(labelWithString: "%")
            u.font = .systemFont(ofSize: 12)
            u.frame = NSRect(x: 312, y: y + 2, width: 20, height: 18)
            [l, f, u].forEach { doc.addSubview($0) }
            fields[dim] = f
        }
        let h = CGFloat(Self.visibleRows) * Self.spacingRow + 4
        let scroll = NSScrollView(frame: NSRect(x: 16, y: top - h, width: 368, height: h))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.documentView = doc
        panel.contentView!.addSubview(scroll)
    }

    public override var helpText: String {
        "Sets the 30 spacing dimensions, mostly in percent of the Full size: line and matrix spacing, "
            + "script heights, fraction and radical gaps, line thicknesses. Rows marked \"(not used)\" are "
            + "kept but do not change the layout here. Apply shows the change in the equation; with "
            + "\"Use for new equations\" on, new equations get it too."
    }

    func show(_ values: [SpacingDimension: Double]) {
        for (dim, f) in fields { f.stringValue = FieldValue.text(values[dim] ?? dim.factoryValue) }
    }

    override func fill() { show(settings.spacing) }
    override func fillFactory() { show(EditorSettings.factorySpacing) }

    private static func rule(_ dim: SpacingDimension) -> NumberRule {
        NumberRule(name: dim.label, range: Equation.spacingRange, unit: "%")
    }

    override func problem() -> FieldProblem? {
        SpacingDimension.allCases.lazy.compactMap { dim in self.fields[dim].flatMap { Self.rule(dim).problem($0) } }.first
    }

    public override func apply() {
        var v = settings.spacing
        for (dim, f) in fields { if let n = Self.rule(dim).value(f) { v[dim] = n } }
        settings.setSpacing(v, forNewEquations: forNewEquations)
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: Define Styles

/// Define Styles, Simple mode (#221): one primary font, one Greek and math font set, and two
/// italic boxes. Mapping from the MathType 7 docs (DL7, Define Styles): the primary font goes to
/// Text, Function, Variable, Vector-Matrix and Number, Vector-Matrix bold, the others plain
/// except Variable (Italic variables); the set's first font goes to L.C. Greek, U.C. Greek and
/// Symbol, plain except L.C. Greek (Italic lower-case Greek); its second font to Extra Math.
/// User 1 and User 2 are not in Simple.
public struct SimpleStyles: Equatable, Sendable {
    public var primary: String
    public var greek: String
    public var extra: String
    public var italicVariables: Bool
    public var italicLowerCaseGreek: Bool

    public init(primary: String, greek: String, extra: String, italicVariables: Bool, italicLowerCaseGreek: Bool) {
        self.primary = primary
        self.greek = greek
        self.extra = extra
        self.italicVariables = italicVariables
        self.italicLowerCaseGreek = italicLowerCaseGreek
    }

    /// The Simple form of `styles`, or nil when Simple cannot show them (the rows differ in a
    /// way the mapping does not make).
    public init?(_ styles: [Style: StyleFont]) {
        func f(_ s: Style) -> StyleFont { styles[s] ?? EditorSettings.factoryStyles[s]! }
        let text = f(.text), lc = f(.lcGreek)
        let s = SimpleStyles(primary: text.family, greek: lc.family, extra: f(.extraMath).family,
                             italicVariables: f(.variable).italic, italicLowerCaseGreek: lc.italic)
        guard s.applied(to: styles) == styles.merging(EditorSettings.factoryStyles, uniquingKeysWith: { a, _ in a }) else {
            return nil
        }
        self = s
    }

    /// The Simple form of the Text and L.C. Greek rows, for a switch from Advanced to Simple.
    public static func nearest(_ styles: [Style: StyleFont]) -> SimpleStyles {
        func f(_ s: Style) -> StyleFont { styles[s] ?? EditorSettings.factoryStyles[s]! }
        return SimpleStyles(primary: f(.text).family, greek: f(.lcGreek).family, extra: f(.extraMath).family,
                            italicVariables: f(.variable).italic, italicLowerCaseGreek: f(.lcGreek).italic)
    }

    /// `styles` with the Simple rows set (User 1 and User 2 kept).
    public func applied(to styles: [Style: StyleFont]) -> [Style: StyleFont] {
        var out = styles.merging(EditorSettings.factoryStyles) { a, _ in a }
        for s: Style in [.text, .function, .number] { out[s] = StyleFont(primary) }
        out[.variable] = StyleFont(primary, italic: italicVariables)
        out[.vectorMatrix] = StyleFont(primary, bold: true)
        out[.lcGreek] = StyleFont(greek, italic: italicLowerCaseGreek)
        out[.ucGreek] = StyleFont(greek)
        out[.symbol] = StyleFont(greek)
        out[.extraMath] = StyleFont(extra)
        return out
    }

    /// The Greek and math font sets in the popup: (title, Greek font, Extra Math font). The 6.x
    /// popup shows "Symbol and MT Extra"; MT Extra is not ours, so the factory set names the
    /// free font that replaces it (best guess, not verified on 6.7h).
    public static let fontSets: [(title: String, greek: String, extra: String)] = [
        ("Symbol and STIX Two Math", "Symbol", "STIX Two Math"),
        ("STIX Two Math", "STIX Two Math", "STIX Two Math"),
    ]

    /// The popup title of a Greek and math font pair.
    public static func title(greek: String, extra: String) -> String {
        fontSets.first { $0.greek == greek && $0.extra == extra }?.title ?? (greek == extra ? greek : "\(greek) and \(extra)")
    }
}

/// Style > Define...: Simple / Advanced (the Mac 5.x dialog, M5 p.42-43). Advanced: one row per
/// style with a font popup and Bold / Italic boxes. Simple: `SimpleStyles` (#221). The dialog
/// opens in Simple when the styles fit it, else in Advanced (best guess, not verified on 6.7h).
@MainActor
public final class DefineStylesDialog: DefineDialog {
    public struct Row {
        public let font: NSPopUpButton
        public let bold: NSButton
        public let italic: NSButton
    }

    public private(set) var rows: [Style: Row] = [:]
    public let simpleButton: NSButton
    public let advancedButton: NSButton
    public let primaryFont: NSPopUpButton
    public let greekFonts: NSPopUpButton
    public let italicVariables: NSButton
    public let italicLowerCaseGreek: NSButton
    private var headers: [NSTextField] = []
    private var simpleViews: [NSView] = []
    /// The form that shows. Not from the state of the buttons: a click changes that before the action.
    public private(set) var isSimple = true

    public init(settings: EditorSettings) {
        let n = EditorSettings.styleOrder.count
        simpleButton = NSButton(radioButtonWithTitle: "Simple", target: nil, action: nil)
        advancedButton = NSButton(radioButtonWithTitle: "Advanced", target: nil, action: nil)
        primaryFont = NSPopUpButton(frame: .zero, pullsDown: false)
        greekFonts = NSPopUpButton(frame: .zero, pullsDown: false)
        italicVariables = NSButton(checkboxWithTitle: "Italic variables", target: nil, action: nil)
        italicLowerCaseGreek = NSButton(checkboxWithTitle: "Italic lower-case Greek", target: nil, action: nil)
        super.init(title: "Define Styles", settings: settings, contentHeight: CGFloat(n + 2) * Self.rowHeight, width: 460,
                   defines: true)
        let content = panel.contentView!
        simpleButton.frame = NSRect(x: 20, y: top - Self.rowHeight + 2, width: 90, height: 18)
        advancedButton.frame = NSRect(x: 120, y: top - Self.rowHeight + 2, width: 110, height: 18)
        for b in [simpleButton, advancedButton] {
            b.target = self
            b.action = #selector(modeChanged(_:))
            content.addSubview(b)
        }
        let rowTop = top - Self.rowHeight
        headers = [
            label("Style", frame: NSRect(x: 20, y: rowTop - Self.rowHeight + 3, width: 120, height: 18), bold: true),
            label("Font", frame: NSRect(x: 140, y: rowTop - Self.rowHeight + 3, width: 180, height: 18), bold: true),
            label("Bold", frame: NSRect(x: 340, y: rowTop - Self.rowHeight + 3, width: 40, height: 18), bold: true),
            label("Italic", frame: NSRect(x: 390, y: rowTop - Self.rowHeight + 3, width: 50, height: 18), bold: true),
        ]
        let families = EditorSettings.fontFamilies
        for (i, style) in EditorSettings.styleOrder.enumerated() {
            let y = rowTop - CGFloat(i + 2) * Self.rowHeight
            headers.append(label(style.displayName, frame: NSRect(x: 20, y: y + 3, width: 120, height: 18)))
            let popup = NSPopUpButton(frame: NSRect(x: 136, y: y, width: 190, height: 22), pullsDown: false)
            popup.controlSize = .small
            popup.font = .systemFont(ofSize: 11)
            popup.addItems(withTitles: families)
            popup.setAccessibilityIdentifier("style.\(style.rawValue).font")
            let bold = NSButton(checkboxWithTitle: "", target: nil, action: nil)
            bold.frame = NSRect(x: 348, y: y + 2, width: 20, height: 18)
            let italic = NSButton(checkboxWithTitle: "", target: nil, action: nil)
            italic.frame = NSRect(x: 400, y: y + 2, width: 20, height: 18)
            popup.setAccessibilityName("\(style.displayName), font")
            bold.setAccessibilityName("\(style.displayName), bold")
            italic.setAccessibilityName("\(style.displayName), italic")
            [popup, bold, italic].forEach { content.addSubview($0) }
            rows[style] = Row(font: popup, bold: bold, italic: italic)
        }
        // Simple: the four controls of the M5 picture, in the rows' place.
        primaryFont.addItems(withTitles: families)
        primaryFont.setAccessibilityIdentifier("style.simple.primary")
        greekFonts.addItems(withTitles: SimpleStyles.fontSets.map(\.title))
        greekFonts.setAccessibilityIdentifier("style.simple.greek")
        let simpleRows: [(String?, NSView)] = [("Primary font:", primaryFont), ("Greek and math fonts:", greekFonts),
                                               (nil, italicVariables), (nil, italicLowerCaseGreek)]
        for (i, (title, view)) in simpleRows.enumerated() {
            let y = rowTop - CGFloat(i + 1) * (Self.rowHeight + 6)
            if let title {
                let l = label(title, frame: NSRect(x: 20, y: y + 3, width: 150, height: 18))
                simpleViews.append(l)
                view.setAccessibilityName(title)
                view.frame = NSRect(x: 176, y: y, width: 240, height: 22)
            } else {
                view.frame = NSRect(x: 176, y: y + 2, width: 240, height: 18)
            }
            content.addSubview(view)
            simpleViews.append(view)
        }
    }

    public override var helpText: String {
        "Sets the font of each style. Simple: one primary font for Text, Function, Variable, "
            + "Vector-Matrix (bold) and Number, and one font set for Greek, Symbol and Extra Math, with "
            + "italic variables and italic lower-case Greek. Advanced: a font, Bold and Italic for each "
            + "style. Apply shows the change in the equation; with \"Use for new equations\" on, new "
            + "equations get it too."
    }

    @objc func modeChanged(_ sender: NSButton) {
        let simple = sender === simpleButton
        guard simple != isSimple else { return } // a click on the form that shows (#573)
        // Carry the values over: Simple shows its form of the Advanced rows, Advanced the mapped rows.
        let current = shownStyles(simple: !simple)
        setMode(simple: simple)
        if simple { showSimple(SimpleStyles.nearest(current)) } else { showRows(current) }
    }

    private func setMode(simple: Bool) {
        isSimple = simple
        simpleButton.state = simple ? .on : .off
        advancedButton.state = simple ? .off : .on
        for v in simpleViews { v.isHidden = !simple }
        for h in headers { h.isHidden = simple }
        for r in rows.values { [r.font, r.bold, r.italic].forEach { $0.isHidden = simple } }
    }

    private func select(_ popup: NSPopUpButton, _ title: String) {
        if popup.item(withTitle: title) == nil { popup.addItem(withTitle: title) }
        popup.selectItem(withTitle: title)
    }

    private func showRows(_ styles: [Style: StyleFont]) {
        for (style, row) in rows {
            let f = styles[style] ?? EditorSettings.factoryStyles[style]!
            select(row.font, f.family)
            row.bold.state = f.bold ? .on : .off
            row.italic.state = f.italic ? .on : .off
        }
    }

    private func showSimple(_ s: SimpleStyles) {
        select(primaryFont, s.primary)
        select(greekFonts, SimpleStyles.title(greek: s.greek, extra: s.extra))
        italicVariables.state = s.italicVariables ? .on : .off
        italicLowerCaseGreek.state = s.italicLowerCaseGreek ? .on : .off
    }

    func show(_ styles: [Style: StyleFont]) {
        showRows(styles)
        let simple = SimpleStyles(styles)
        showSimple(simple ?? SimpleStyles.nearest(styles))
        setMode(simple: simple != nil)
    }

    /// The styles the controls show, from the Simple form or from the rows.
    private func shownStyles(simple: Bool) -> [Style: StyleFont] {
        var s = settings.styles
        if simple {
            let title = greekFonts.titleOfSelectedItem ?? ""
            let set = SimpleStyles.fontSets.first { $0.title == title }
            let lc = rows[.lcGreek]?.font.titleOfSelectedItem ?? "Symbol"
            let extra = rows[.extraMath]?.font.titleOfSelectedItem ?? "STIX Two Math"
            let simpleForm = SimpleStyles(primary: primaryFont.titleOfSelectedItem ?? "Times",
                                          greek: set?.greek ?? lc, extra: set?.extra ?? extra,
                                          italicVariables: italicVariables.state == .on,
                                          italicLowerCaseGreek: italicLowerCaseGreek.state == .on)
            return simpleForm.applied(to: s)
        }
        for (style, row) in rows {
            guard let family = row.font.titleOfSelectedItem else { continue }
            s[style] = StyleFont(family, bold: row.bold.state == .on, italic: row.italic.state == .on)
        }
        return s
    }

    override func fill() { show(settings.styles) }
    override func fillFactory() { show(EditorSettings.factoryStyles) }

    public override func apply() {
        settings.setStyles(shownStyles(simple: isSimple), forNewEquations: forNewEquations)
    }
}

// MARK: Other style / size

/// Style > Other...: a font, bold, italic for the selection or the next characters.
@MainActor
public final class OtherStyleDialog: DefineDialog {
    public let font: NSPopUpButton
    public let bold: NSButton
    public let italic: NSButton
    /// Called with the choice on OK.
    public var onChoose: ((FontChoice) -> Void)?

    public init(settings: EditorSettings, initial: FontChoice? = nil) {
        font = NSPopUpButton(frame: .zero, pullsDown: false)
        bold = NSButton(checkboxWithTitle: "Bold", target: nil, action: nil)
        italic = NSButton(checkboxWithTitle: "Italic", target: nil, action: nil)
        super.init(title: "Other Style", settings: settings, contentHeight: 2 * Self.rowHeight, width: 400)
        factoryButton.isHidden = true
        applyButton.isHidden = true
        _ = label("Font:", frame: NSRect(x: 20, y: top - Self.rowHeight + 3, width: 50, height: 18))
        font.frame = NSRect(x: 70, y: top - Self.rowHeight, width: 220, height: 24)
        font.addItems(withTitles: EditorSettings.fontFamilies)
        font.setAccessibilityName("Font:")
        bold.frame = NSRect(x: 70, y: top - 2 * Self.rowHeight, width: 80, height: 18)
        italic.frame = NSRect(x: 160, y: top - 2 * Self.rowHeight, width: 80, height: 18)
        [font, bold, italic].forEach { panel.contentView!.addSubview($0) }
        let start = initial ?? FontChoice(family: "Times")
        if font.item(withTitle: start.family) == nil { font.addItem(withTitle: start.family) }
        font.selectItem(withTitle: start.family)
        bold.state = start.bold ? .on : .off
        italic.state = start.italic ? .on : .off
    }

    public var choice: FontChoice {
        FontChoice(family: font.titleOfSelectedItem ?? "Times", bold: bold.state == .on, italic: italic.state == .on)
    }

    public override func apply() { onChoose?(choice) }
}

/// Size > Other...: a point size for the selection or the next characters.
@MainActor
public final class OtherSizeDialog: DefineDialog {
    public private(set) var field: NSTextField!
    public var onChoose: ((Double) -> Void)?

    public init(settings: EditorSettings, initial: Double = 12) {
        super.init(title: "Other Size", settings: settings, contentHeight: Self.rowHeight, width: 360, hasFields: true)
        factoryButton.isHidden = true
        applyButton.isHidden = true
        _ = label("Size:", frame: NSRect(x: 20, y: top - Self.rowHeight + 3, width: 50, height: 18))
        field = numberField(frame: NSRect(x: 70, y: top - Self.rowHeight, width: 70, height: 22), identifier: "otherSize",
                            name: "Size:", unit: "pt")
        _ = label("pt", frame: NSRect(x: 146, y: top - Self.rowHeight + 3, width: 30, height: 18))
        field.stringValue = FieldValue.text(initial)
    }

    private let rule = NumberRule(name: "Size", range: SizeDefinition.fullRange, unit: "pt")

    override func problem() -> FieldProblem? { rule.problem(field) }

    public override func apply() { if let v = rule.value(field) { onChoose?(v) } }
}

// MARK: Other Zoom

/// View > Zoom > Other…: a zoom in percent, 25 to 800 (#84).
@MainActor
public final class OtherZoomDialog: DefineDialog {
    public private(set) var field: NSTextField!
    /// The zoom chosen (1 = 100%).
    public var onChoose: ((CGFloat) -> Void)?

    public init(settings: EditorSettings, initial: CGFloat = EditorSettings.defaultZoom) {
        super.init(title: "Other Zoom", settings: settings, contentHeight: Self.rowHeight, width: 360, hasFields: true)
        factoryButton.isHidden = true
        applyButton.isHidden = true
        _ = label("Zoom:", frame: NSRect(x: 20, y: top - Self.rowHeight + 3, width: 50, height: 18))
        field = numberField(frame: NSRect(x: 70, y: top - Self.rowHeight, width: 70, height: 22), identifier: "otherZoom",
                            name: "Zoom:", unit: "%")
        _ = label("%", frame: NSRect(x: 146, y: top - Self.rowHeight + 3, width: 30, height: 18))
        field.stringValue = FieldValue.text((initial * 100).rounded())
    }

    private let rule = NumberRule(name: "Zoom", range: Double(EditorSettings.zoomRange.lowerBound) * 100...Double(EditorSettings.zoomRange.upperBound) * 100,
                                  unit: "%")

    override func problem() -> FieldProblem? { rule.problem(field) }

    public override func apply() { if let v = rule.value(field) { onChoose?(CGFloat(v) / 100) } }
}
