// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathLayout

/// Format > Color (docs/reference/mathtype6-mac-ui.md section 4, #164): the basic colors, then
/// Other… (a color well). The status bar shows the color at the insertion point. Black is the
/// default and is stored as no color. Names and values: best guess, not verified on 6.7h
/// (MathType 7 lists the basic colors; we use the pure RGB primaries and secondaries).
@MainActor
public enum ColorMenu {
    public static let title = "Color"
    public static let otherTitle = "Other…"

    /// The basic colors, in menu order. The item tag is the index.
    nonisolated public static let colors: [(name: String, color: EquationColor)] = [
        ("Black", .black),
        ("Red", EquationColor(red: 255, green: 0, blue: 0)),
        ("Green", EquationColor(red: 0, green: 255, blue: 0)),
        ("Blue", EquationColor(red: 0, green: 0, blue: 255)),
        ("Cyan", EquationColor(red: 0, green: 255, blue: 255)),
        ("Magenta", EquationColor(red: 255, green: 0, blue: 255)),
        ("Yellow", EquationColor(red: 255, green: 255, blue: 0)),
    ]

    public static let editTitle = "Edit Color Menu…"

    /// The menu's delegate: it fills the menu from the stored list each time it opens (#234).
    static let delegate = ColorMenuDelegate(settings: .shared)

    static func menu() -> NSMenu {
        let m = NSMenu(title: title)
        fill(m, with: colors.map { MenuColor(name: $0.name, color: $0.color) })
        m.delegate = delegate
        return m
    }

    /// The colors (each item carries its color as "#RRGGBB"), Other… and Edit Color Menu….
    static func fill(_ m: NSMenu, with list: [MenuColor]) {
        m.removeAllItems()
        for (i, c) in list.enumerated() {
            let item = m.addItem(withTitle: c.name, action: #selector(EquationView.setColorFromMenu(_:)), keyEquivalent: "")
            item.tag = i
            item.representedObject = c.color.hex
        }
        m.addItem(.separator())
        m.addItem(withTitle: otherTitle, action: #selector(EquationView.otherColor(_:)), keyEquivalent: "")
        m.addItem(withTitle: editTitle, action: #selector(EditorWindowController.editColorMenu(_:)), keyEquivalent: "")
    }

    /// The status bar name of a color: its name in `list`, else "#RRGGBB"; nil is Black.
    nonisolated public static func name(_ color: EquationColor?, in list: [MenuColor]? = nil) -> String {
        let c = color ?? .black
        if let list { return list.first { $0.color == c }?.name ?? (c == .black ? "Black" : c.hex) }
        return colors.first { $0.color == c }?.name ?? c.hex
    }

    /// Other…: see `OtherColorDialog`. Nil: cancelled.
    public static func run(_ start: EquationColor?) -> EquationColor? { OtherColorDialog.run(start) }

    /// An AppKit color as 8-bit sRGB.
    public static func rgb(_ color: NSColor) -> EquationColor {
        let c = color.usingColorSpace(.sRGB) ?? .black
        func byte(_ v: CGFloat) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        return EquationColor(red: byte(c.redComponent), green: byte(c.greenComponent), blue: byte(c.blueComponent))
    }
}

extension EquationView {
    /// Format > Color: colors the selection or the next typed characters.
    @discardableResult
    public func applyColor(_ color: EquationColor?) -> Bool {
        guard completeTeXEntry() else { return false }
        var s = state
        guard s.applyColor(color) else { return false }
        state = s
        return true
    }

    @objc public func setColorFromMenu(_ sender: NSMenuItem) {
        guard let c = Self.menuColor(of: sender) else { return }
        applyColor(c)
    }

    /// The color of a Format > Color item: its "#RRGGBB", else the basic color of its tag.
    static func menuColor(of item: NSMenuItem) -> EquationColor? {
        if let hex = item.representedObject as? String { return EquationColor(hex: hex) }
        return ColorMenu.colors.indices.contains(item.tag) ? ColorMenu.colors[item.tag].color : nil
    }

    @objc public func otherColor(_ sender: Any?) {
        guard completeTeXEntry() else { return }
        let current = state.currentColors.count == 1 ? state.currentColors.first! : nil
        guard let c = colorPrompt(current) else { return }
        applyColor(c)
    }

    /// Check marks for Format > Color: the color of the selection (none if mixed) or of the next
    /// characters. Returns nil for other items.
    func validateColor(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(setColorFromMenu(_:)):
            let colors = state.currentColors
            let c = Self.menuColor(of: item)
            item.state = colors.count == 1 && (colors.first! ?? .black) == c ? .on : .off
            return true
        case #selector(otherColor(_:)):
            return true
        default:
            return nil
        }
    }
}

// MARK: Edit Color Menu (#234)

/// A Format > Color menu entry: a name and a color.
public struct MenuColor: Codable, Equatable, Sendable {
    public var name: String
    public var color: EquationColor

    public init(name: String, color: EquationColor) {
        self.name = name
        self.color = color
    }
}

extension EditorSettings {
    static let colorMenuKey = "MTRColorMenu"
    static let defaultColorKey = "MTRDefaultEquationColor"

    /// The Format > Color menu (Edit Color Menu…, #234); the factory list is `ColorMenu.colors`.
    public var menuColors: [MenuColor] {
        if let data = defaults.data(forKey: Self.colorMenuKey),
           let list = try? JSONDecoder().decode([MenuColor].self, from: data) { return list }
        return ColorMenu.colors.map { MenuColor(name: $0.name, color: $0.color) }
    }

    /// The color new equations type in (Edit Color Menu > Set as default…). Nil: black.
    public var defaultEquationColor: EquationColor? {
        defaults.string(forKey: Self.defaultColorKey).flatMap(EquationColor.init(hex:))
    }

    public func setColorMenu(_ list: [MenuColor], defaultColor: EquationColor?) {
        defaults.set(try? JSONEncoder().encode(list), forKey: Self.colorMenuKey)
        let d = defaultColor == .black ? nil : defaultColor
        if let d { defaults.set(d.hex, forKey: Self.defaultColorKey) } else { defaults.removeObject(forKey: Self.defaultColorKey) }
        onChange?()
    }
}

/// Fills Format > Color from the stored list each time it opens.
@MainActor
public final class ColorMenuDelegate: NSObject, NSMenuDelegate {
    let settings: EditorSettings
    public init(settings: EditorSettings) { self.settings = settings }
    public func menuNeedsUpdate(_ menu: NSMenu) { ColorMenu.fill(menu, with: settings.menuColors) }
}

/// Format > Color > Edit Color Menu… (DL7): the list, Up, Down, New…, Edit…, Remove, Set as
/// default…, and Default Settings (the factory menu, black). The checked color is the default.
@MainActor
public final class EditColorMenuDialog: DefineDialog, NSTableViewDataSource, NSTableViewDelegate {
    public private(set) var colors: [MenuColor] = []
    public private(set) var defaultColor: EquationColor = .black
    public let table = NSTableView()
    /// Asks for a name and a color, starting from the given one. Nil: cancelled. Tests replace it.
    public var prompt: (MenuColor) -> MenuColor? = { EditColorMenuDialog.runPrompt($0) }

    public init(settings: EditorSettings) {
        super.init(title: "Edit Color Menu", settings: settings, contentHeight: 230, width: 440)
        factoryButton.title = "Default Settings"
        applyButton.isHidden = true
        let content = panel.contentView!
        for id in ["check", "swatch", "name"] {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.width = id == "name" ? 150 : 22
            table.addTableColumn(col)
        }
        table.headerView = nil
        table.setAccessibilityName("Colors")
        table.dataSource = self
        table.delegate = self
        let scroll = NSScrollView(frame: NSRect(x: 20, y: top - 220, width: 220, height: 220))
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        content.addSubview(scroll)
        let buttons: [(String, Selector)] = [
            ("Up", #selector(upPressed(_:))), ("Down", #selector(downPressed(_:))), ("New…", #selector(newPressed(_:))),
            ("Edit…", #selector(editPressed(_:))), ("Remove", #selector(removePressed(_:))),
            ("Set as default", #selector(defaultPressed(_:))),
        ]
        for (i, (title, action)) in buttons.enumerated() {
            let b = NSButton(title: title, target: self, action: action)
            b.frame = NSRect(x: 252, y: top - 30 - CGFloat(i) * 34, width: 150, height: 30)
            content.addSubview(b)
        }
    }

    func show(_ list: [MenuColor], defaultColor d: EquationColor?) {
        colors = list
        defaultColor = d ?? .black
        table.reloadData()
    }

    override func fill() { show(settings.menuColors, defaultColor: settings.defaultEquationColor) }
    override func fillFactory() { show(ColorMenu.colors.map { MenuColor(name: $0.name, color: $0.color) }, defaultColor: nil) }

    /// The selected row, kept here: the table's own selection does not survive `reloadData`.
    private var selectedRow = -1

    public func select(_ row: Int) {
        selectedRow = row
        table.selectRowIndexes([row], byExtendingSelection: false)
    }

    var selected: Int? { colors.indices.contains(selectedRow) ? selectedRow : nil }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        if table.selectedRow >= 0 { selectedRow = table.selectedRow }
    }

    public func moveUp() {
        guard let i = selected, i > 0 else { AlertSound.play(); return }
        colors.swapAt(i, i - 1)
        table.reloadData()
        select(i - 1)
    }

    public func moveDown() {
        guard let i = selected, i + 1 < colors.count else { AlertSound.play(); return }
        colors.swapAt(i, i + 1)
        table.reloadData()
        select(i + 1)
    }

    /// New…: a color, first a copy of the selected one (DL7), after it.
    public func newColor() {
        let start = selected.map { colors[$0] } ?? MenuColor(name: "New color", color: .black)
        guard let c = prompt(start) else { return }
        let at = (selected ?? colors.count - 1) + 1
        colors.insert(c, at: at)
        table.reloadData()
        select(at)
    }

    public func editColor() {
        guard let i = selected, let c = prompt(colors[i]) else { return }
        colors[i] = c
        table.reloadData()
    }

    public func removeColor() {
        guard let i = selected else { AlertSound.play(); return }
        colors.remove(at: i)
        table.reloadData()
        selectedRow = -1
    }

    public func setAsDefault() {
        guard let i = selected else { AlertSound.play(); return }
        defaultColor = colors[i].color
        table.reloadData()
    }

    @objc func upPressed(_ sender: Any?) { moveUp() }
    @objc func downPressed(_ sender: Any?) { moveDown() }
    @objc func newPressed(_ sender: Any?) { newColor() }
    @objc func editPressed(_ sender: Any?) { editColor() }
    @objc func removePressed(_ sender: Any?) { removeColor() }
    @objc func defaultPressed(_ sender: Any?) { setAsDefault() }

    public override func apply() { settings.setColorMenu(colors, defaultColor: defaultColor) }

    public func numberOfRows(in tableView: NSTableView) -> Int { colors.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let c = colors[row]
        switch tableColumn?.identifier.rawValue {
        case "check":
            let check = NSTextField(labelWithString: c.color == defaultColor ? "✓" : "")
            if c.color == defaultColor { check.setAccessibilityName("Default color") }
            return check
        case "swatch":
            let v = NSView()
            v.wantsLayer = true
            v.layer?.backgroundColor = Renderer.cgColor(c.color)
            return v
        default: return NSTextField(labelWithString: c.name)
        }
    }

    /// New… / Edit…: a name field and a color well in an alert.
    static func runPrompt(_ start: MenuColor) -> MenuColor? {
        let alert = AppAlert.editorDialog()
        alert.messageText = "Color"
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: start.name)
        field.frame = NSRect(x: 0, y: 34, width: 200, height: 22)
        let well = NSColorWell(frame: NSRect(x: 0, y: 0, width: 60, height: 28))
        well.color = NSColor(cgColor: Renderer.cgColor(start.color)) ?? .black
        field.setAccessibilityName("Name")
        well.setAccessibilityName("Color")
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 56))
        box.addSubview(field)
        box.addSubview(well)
        alert.accessoryView = box
        alert.window.initialFirstResponder = field
        defer { ColorsPanel.close(for: box) }
        guard Presentation.presenter.runModal(alert) == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        return MenuColor(name: name.isEmpty ? start.name : name, color: ColorMenu.rgb(well.color))
    }
}

/// The Colors panel of macOS. A click on a color well opens it, and it stays open without the dialog of the well: each
/// dialog with a well closes it (#248, #574).
@MainActor
enum ColorsPanel {
    /// The user opened it at least once. Tests replace this and `hide`: they do not show the panel.
    static var exists: () -> Bool = { NSColorPanel.sharedColorPanelExists }
    static var hide: ([NSColorWell]) -> Void = { wells in
        wells.forEach { $0.deactivate() }
        NSColorPanel.shared.orderOut(nil)
    }

    /// The dialog that shows `view` closes.
    static func close(for view: NSView?) {
        func wells(_ v: NSView) -> [NSColorWell] { (v as? NSColorWell).map { [$0] } ?? v.subviews.flatMap(wells) }
        let all = view.map(wells) ?? []
        // Not if the user did not open the panel: `hide` makes it (13 to 49 MB).
        if !all.isEmpty, exists() { hide(all) }
    }
}

/// Format > Color > Other… (#164): a color well and a "#RRGGBB" field in an alert. The system
/// Colors panel that the well opens takes no typing while the alert is modal, so the alert has
/// its own field; the panel closes with the alert (#248).
@MainActor
public final class OtherColorDialog: NSObject {
    public let alert: NSAlert
    public let well = NSColorWell(frame: NSRect(x: 0, y: 0, width: 60, height: 28))
    public let hexField = NSTextField(string: "")
    private var check: AlertCheck!
    /// The dialog that is up (for tests).
    static var current: OtherColorDialog?

    public init(start: EquationColor?) {
        alert = AppAlert.editorDialog()
        alert.messageText = "Color"
        alert.informativeText = "Choose the color for the selection or the next characters: pick it, or type it as #RRGGBB."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        super.init()
        let c = start ?? .black
        well.color = NSColor(cgColor: Renderer.cgColor(c)) ?? .black
        well.setAccessibilityName("Color")
        well.target = self
        well.action = #selector(wellChanged(_:))
        hexField.stringValue = c.hex
        hexField.placeholderString = "#RRGGBB"
        hexField.setAccessibilityIdentifier("color.hex")
        hexField.setAccessibilityName("Color as #RRGGBB")
        hexField.frame = NSRect(x: 70, y: 3, width: 100, height: 22)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 180, height: 28))
        box.addSubview(well)
        box.addSubview(hexField)
        alert.accessoryView = box
        alert.window.initialFirstResponder = hexField
        check = AlertCheck(alert) { [hexField] in
            Self.typed(hexField) == nil ? FieldProblem(field: hexField, message: "Type the color as #RRGGBB, for example #FF8000.") : nil
        }
    }

    @objc func wellChanged(_ sender: NSColorWell) { hexField.stringValue = ColorMenu.rgb(sender.color).hex }

    private static func typed(_ field: NSTextField) -> EquationColor? {
        EquationColor(hex: field.stringValue.trimmingCharacters(in: .whitespaces))
    }

    /// The typed color. The dialog closes only with one (#505); a pick in the well goes into the field.
    public var color: EquationColor { Self.typed(hexField) ?? ColorMenu.rgb(well.color) }

    /// Shows it modally; nil on Cancel. The Colors panel closes either way.
    public static func run(_ start: EquationColor?) -> EquationColor? {
        let d = OtherColorDialog(start: start)
        current = d
        defer {
            current = nil
            ColorsPanel.close(for: d.well)
        }
        guard Presentation.presenter.runModal(d.alert) == .alertFirstButtonReturn else { return nil }
        return d.color
    }
}

/// An alert with the app icon (#239, #253): the bundle's icon (#374), or the code-drawn one when
/// there is no icon file. App-level alerts (welcome, Report a Bug, launch and error alerts)
/// follow the system look; the editor's dialogs use `editorDialog()`, which stays light (#444).
@MainActor
public enum AppAlert {
    public static func make() -> NSAlert {
        let a = NSAlert()
        a.icon = StatusIcon.bundleAppIcon()
        // One Cmd+Z undoes one edit in the alert's fields (#382).
        ModalUndo.install()
        return a
    }

    /// An alert for a dialog opened from the editor (Fence Alignment, Matrix, Color, the Load
    /// from Default Settings confirm...): light in Dark Mode, like the editor window and the
    /// Define dialogs (#444).
    public static func editorDialog() -> NSAlert {
        let a = make()
        a.window.appearance = NSAppearance(named: .aqua)
        return a
    }
}
