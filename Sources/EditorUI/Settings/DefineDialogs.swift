import AppKit
import MathCore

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
    /// False: a panel of its own beside the editor window, not a sheet over it.
    public let presentsAsSheet: Bool

    static let rowHeight: CGFloat = 24
    static let buttonBar: CGFloat = 48

    /// Narrowest panel where Factory Settings does not run into Apply.
    static let minimumWidth: CGFloat = 440

    static let checkboxRow: CGFloat = 26
    static let newEquationsTitle = "Use for new equations"

    /// `defines`: a Define dialog (a panel with "Use for new equations"), else an Other dialog (a sheet).
    init(title: String, settings: EditorSettings, contentHeight: CGFloat, width: CGFloat = minimumWidth,
         defines: Bool = false) {
        let width = max(width, Self.minimumWidth)
        self.settings = settings
        presentsAsSheet = !defines
        let height = contentHeight + Self.buttonBar + 16 + (defines ? Self.checkboxRow : 0)
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                        styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = title
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .aqua)
        super.init()
        let content = panel.contentView!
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
            box.frame = NSRect(x: 18, y: Self.buttonBar + 2, width: 220, height: 18)
            box.setAccessibilityIdentifier("define.useForNewEquations")
            content.addSubview(box)
            forNewEquationsBox = box
        }
    }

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

    func numberField(frame: NSRect, identifier: String) -> NSTextField {
        let f = NSTextField(frame: frame)
        f.alignment = .right
        f.font = .systemFont(ofSize: 12)
        f.setAccessibilityIdentifier(identifier)
        panel.contentView!.addSubview(f)
        return f
    }

    static func format(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%g", v)
    }

    static func number(_ field: NSTextField) -> Double? {
        let t = field.stringValue.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "pt", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let v = Double(t), v.isFinite, v >= 0 else { return nil }
        return v
    }

    // MARK: Subclass hooks

    /// Shows the settings values in the fields.
    func fill() {}
    /// Shows the factory values in the fields (saved on Apply / OK).
    func fillFactory() {}
    /// Writes the fields to the settings.
    public func apply() {}
    /// The field whose value OK or Apply cannot take, if any (nil: all good).
    func invalidField() -> NSTextField? { nil }

    // MARK: Buttons

    @objc func factoryPressed(_ sender: Any?) { fillFactory() }
    @objc func applyPressed(_ sender: Any?) { if accepted() { apply() } }
    @objc func okPressed(_ sender: Any?) {
        guard accepted() else { return }
        apply()
        close()
    }

    /// A bad value: beep, and the dialog stays open with that field selected (#93).
    private func accepted() -> Bool {
        guard let field = invalidField() else { return true }
        NSSound.beep()
        panel.makeFirstResponder(field)
        field.selectText(nil)
        return false
    }
    @objc func cancelPressed(_ sender: Any?) { close() }

    public func pressFactorySettings() { factoryPressed(nil) }
    public func pressOK() { okPressed(nil) }

    /// Opens the dialog: a sheet on `window`, or for a Define dialog a panel beside it, so the
    /// equation shows the effect of Apply. With no window, a centered panel.
    public func show(on window: NSWindow?) {
        fill()
        if let window, presentsAsSheet {
            Presentation.presenter.beginSheet(panel, on: window)
            return
        }
        if let window {
            panel.setFrameOrigin(Self.origin(for: panel.frame.size, beside: window.frame, in: window.screen?.visibleFrame))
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

    /// Where a panel of `size` goes so it does not cover `editor`: to its right, else to its
    /// left, else below it, else above; top aligned with the editor when beside it.
    nonisolated static func origin(for size: NSSize, beside editor: NSRect, in screen: NSRect?, gap: CGFloat = 8) -> NSPoint {
        let s = screen ?? NSRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6)
        let y = min(max(editor.maxY - size.height, s.minY), s.maxY - size.height)
        if editor.maxX + gap + size.width <= s.maxX { return NSPoint(x: editor.maxX + gap, y: y) }
        if editor.minX - gap - size.width >= s.minX { return NSPoint(x: editor.minX - gap - size.width, y: y) }
        let x = min(max(editor.minX, s.minX), s.maxX - size.width)
        if editor.minY - gap - size.height >= s.minY { return NSPoint(x: x, y: editor.minY - gap - size.height) }
        return NSPoint(x: x, y: min(editor.maxY + gap, s.maxY - size.height))
    }

    func close() {
        if let parent = panel.sheetParent { parent.endSheet(panel) } else { panel.orderOut(nil) }
        onClose?()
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

    public init(settings: EditorSettings = .shared) {
        super.init(title: "Define Sizes", settings: settings, contentHeight: CGFloat(Self.rows.count) * Self.rowHeight,
                   width: 380, defines: true)
        for (i, (role, name, unit)) in Self.rows.enumerated() {
            let y = top - CGFloat(i + 1) * Self.rowHeight
            _ = label(name, frame: NSRect(x: 20, y: y + 3, width: 200, height: 18))
            let f = numberField(frame: NSRect(x: 230, y: y, width: 70, height: 22), identifier: "size.\(role?.rawValue ?? "increment")")
            _ = label(unit, frame: NSRect(x: 306, y: y + 3, width: 30, height: 18))
            if let role { fields[role] = f } else { incrementField = f }
        }
    }

    func show(_ t: SizeTable) {
        for (role, f) in fields {
            f.stringValue = Self.format(role == .full ? t.fullPoints : (t.percent[role] ?? 100))
        }
        incrementField.stringValue = Self.format(t.increment)
    }

    override func fill() { show(settings.sizes) }
    override func fillFactory() { show(EditorSettings.factorySizes) }

    public override func apply() {
        var t = settings.sizes
        for (role, f) in fields {
            guard let v = Self.number(f), v > 0 else { continue }
            if role == .full { t.fullPoints = v } else { t.percent[role] = v }
        }
        if let v = Self.number(incrementField), v > 0 { t.increment = v }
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

    public init(settings: EditorSettings = .shared) {
        let rows = SpacingDimension.allCases.count
        super.init(title: "Define Spacing", settings: settings,
                   contentHeight: CGFloat(Self.visibleRows) * Self.spacingRow + 4, width: 400, defines: true)
        // A scrolling list of rows: label, value, unit.
        let docHeight = CGFloat(rows) * Self.spacingRow
        let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: 350, height: docHeight))
        for (i, dim) in SpacingDimension.allCases.enumerated() {
            let y = CGFloat(i) * Self.spacingRow
            // Rows with no layout meaning here say so (#157).
            let l = NSTextField(labelWithString: EditorSettings.unusedDimensions.contains(dim) ? "\(dim.label) (not used)" : dim.label)
            l.font = .systemFont(ofSize: 12)
            l.frame = NSRect(x: 8, y: y + 2, width: 230, height: 18)
            let f = NSTextField(frame: NSRect(x: 244, y: y, width: 64, height: 21))
            f.alignment = .right
            f.font = .systemFont(ofSize: 12)
            f.setAccessibilityIdentifier("spacing.\(dim.rawValue)")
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

    func show(_ values: [SpacingDimension: Double]) {
        for (dim, f) in fields { f.stringValue = Self.format(values[dim] ?? dim.factoryValue) }
    }

    override func fill() { show(settings.spacing) }
    override func fillFactory() { show(EditorSettings.factorySpacing) }

    public override func apply() {
        var v = settings.spacing
        for (dim, f) in fields { if let n = Self.number(f) { v[dim] = n } }
        settings.setSpacing(v, forNewEquations: forNewEquations)
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: Define Styles

/// Style > Define...: one row per style with a font popup and Bold / Italic boxes
/// (the Advanced form of the Mac 5.x dialog).
@MainActor
public final class DefineStylesDialog: DefineDialog {
    public struct Row {
        public let font: NSPopUpButton
        public let bold: NSButton
        public let italic: NSButton
    }

    public private(set) var rows: [Style: Row] = [:]

    public init(settings: EditorSettings = .shared) {
        let n = EditorSettings.styleOrder.count
        super.init(title: "Define Styles", settings: settings, contentHeight: CGFloat(n + 1) * Self.rowHeight, width: 460,
                   defines: true)
        _ = label("Style", frame: NSRect(x: 20, y: top - Self.rowHeight + 3, width: 120, height: 18), bold: true)
        _ = label("Font", frame: NSRect(x: 140, y: top - Self.rowHeight + 3, width: 180, height: 18), bold: true)
        _ = label("Bold", frame: NSRect(x: 340, y: top - Self.rowHeight + 3, width: 40, height: 18), bold: true)
        _ = label("Italic", frame: NSRect(x: 390, y: top - Self.rowHeight + 3, width: 50, height: 18), bold: true)
        let families = EditorSettings.fontFamilies
        for (i, style) in EditorSettings.styleOrder.enumerated() {
            let y = top - CGFloat(i + 2) * Self.rowHeight
            _ = label(style.displayName, frame: NSRect(x: 20, y: y + 3, width: 120, height: 18))
            let popup = NSPopUpButton(frame: NSRect(x: 136, y: y, width: 190, height: 22), pullsDown: false)
            popup.controlSize = .small
            popup.font = .systemFont(ofSize: 11)
            popup.addItems(withTitles: families)
            popup.setAccessibilityIdentifier("style.\(style.rawValue).font")
            let bold = NSButton(checkboxWithTitle: "", target: nil, action: nil)
            bold.frame = NSRect(x: 348, y: y + 2, width: 20, height: 18)
            let italic = NSButton(checkboxWithTitle: "", target: nil, action: nil)
            italic.frame = NSRect(x: 400, y: y + 2, width: 20, height: 18)
            [popup, bold, italic].forEach { panel.contentView!.addSubview($0) }
            rows[style] = Row(font: popup, bold: bold, italic: italic)
        }
    }

    func show(_ styles: [Style: StyleFont]) {
        for (style, row) in rows {
            let f = styles[style] ?? EditorSettings.factoryStyles[style]!
            if row.font.item(withTitle: f.family) == nil { row.font.addItem(withTitle: f.family) }
            row.font.selectItem(withTitle: f.family)
            row.bold.state = f.bold ? .on : .off
            row.italic.state = f.italic ? .on : .off
        }
    }

    override func fill() { show(settings.styles) }
    override func fillFactory() { show(EditorSettings.factoryStyles) }

    public override func apply() {
        var s = settings.styles
        for (style, row) in rows {
            guard let family = row.font.titleOfSelectedItem else { continue }
            s[style] = StyleFont(family, bold: row.bold.state == .on, italic: row.italic.state == .on)
        }
        settings.setStyles(s, forNewEquations: forNewEquations)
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

    public init(settings: EditorSettings = .shared, initial: FontChoice? = nil) {
        font = NSPopUpButton(frame: .zero, pullsDown: false)
        bold = NSButton(checkboxWithTitle: "Bold", target: nil, action: nil)
        italic = NSButton(checkboxWithTitle: "Italic", target: nil, action: nil)
        super.init(title: "Other Style", settings: settings, contentHeight: 2 * Self.rowHeight, width: 400)
        factoryButton.isHidden = true
        applyButton.isHidden = true
        _ = label("Font:", frame: NSRect(x: 20, y: top - Self.rowHeight + 3, width: 50, height: 18))
        font.frame = NSRect(x: 70, y: top - Self.rowHeight, width: 220, height: 24)
        font.addItems(withTitles: EditorSettings.fontFamilies)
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

    public init(settings: EditorSettings = .shared, initial: Double = 12) {
        super.init(title: "Other Size", settings: settings, contentHeight: Self.rowHeight, width: 360)
        factoryButton.isHidden = true
        applyButton.isHidden = true
        _ = label("Size:", frame: NSRect(x: 20, y: top - Self.rowHeight + 3, width: 50, height: 18))
        field = numberField(frame: NSRect(x: 70, y: top - Self.rowHeight, width: 70, height: 22), identifier: "otherSize")
        _ = label("pt", frame: NSRect(x: 146, y: top - Self.rowHeight + 3, width: 30, height: 18))
        field.stringValue = Self.format(initial)
    }

    override func invalidField() -> NSTextField? {
        guard let v = Self.number(field), v > 0 else { return field }
        return nil
    }

    public override func apply() {
        guard let v = Self.number(field), v > 0 else { NSSound.beep(); return }
        onChoose?(v)
    }
}

// MARK: Other Zoom

/// View > Zoom > Other…: a zoom in percent, 25 to 800 (#84).
@MainActor
public final class OtherZoomDialog: DefineDialog {
    public private(set) var field: NSTextField!
    /// The zoom chosen (1 = 100%).
    public var onChoose: ((CGFloat) -> Void)?

    public init(settings: EditorSettings = .shared, initial: CGFloat = EditorSettings.defaultZoom) {
        super.init(title: "Other Zoom", settings: settings, contentHeight: Self.rowHeight, width: 360)
        factoryButton.isHidden = true
        applyButton.isHidden = true
        _ = label("Zoom:", frame: NSRect(x: 20, y: top - Self.rowHeight + 3, width: 50, height: 18))
        field = numberField(frame: NSRect(x: 70, y: top - Self.rowHeight, width: 70, height: 22), identifier: "otherZoom")
        _ = label("%", frame: NSRect(x: 146, y: top - Self.rowHeight + 3, width: 30, height: 18))
        field.stringValue = Self.format((initial * 100).rounded())
    }

    override func invalidField() -> NSTextField? {
        guard let v = Self.number(field), EditorSettings.zoomRange.contains(CGFloat(v) / 100) else { return field }
        return nil
    }

    public override func apply() {
        let range = EditorSettings.zoomRange
        guard let v = Self.number(field), range.contains(CGFloat(v) / 100) else { NSSound.beep(); return }
        onChoose?(CGFloat(v) / 100)
    }
}
