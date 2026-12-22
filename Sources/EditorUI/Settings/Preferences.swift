// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathExport

// Preferences menu items (#222): Functions Recognized, Cut and Copy, Workspace.

/// Preferences > Cut and Copy Preferences… (MathType 7 docs, DL7): what Cut and Copy put on
/// the clipboard. The default is the equation object (here the PDF picture with its data). The
/// other choice is a translation, LaTeX or MathML, as text.
public struct CopyPreferences: Codable, Equatable, Sendable {
    public enum Format: String, Codable, CaseIterable, Sendable { case equation, latex, mathML }
    public var format = Format.equation
    /// "Include translator name in translation" (default off: best guess, not in the docs).
    public var includeTranslatorName = false
    /// "Include MathType data in translation": the docs say it "should normally be checked".
    /// Paste reads the equation back from it.
    public var includeEquationData = true
    public init() {}

    public static let translatorNames: [Format: String] = [.latex: "LaTeX", .mathML: "MathML"]

    /// The text Cut and Copy put on the clipboard, or nil for the equation object.
    public func text(for equation: Equation, functions: [String] = AutoStyle.functionNames) -> String? {
        let body: String
        switch format {
        case .equation: return nil
        case .latex: body = LaTeXWriter.latex(equation, functions: functions)
        case .mathML: body = MathMLWriter.mathML(equation, functions: functions)
        }
        func comment(_ s: String) -> String { format == .latex ? "% " + s : "<!-- " + s + " -->" }
        var lines: [String] = []
        if includeTranslatorName { lines.append(comment("Translator: \(Self.translatorNames[format]!) (\(AppInfo.name))")) }
        lines.append(body)
        if includeEquationData, let data = try? Payload.encodeForText(equation) { lines.append(comment(data)) }
        return lines.joined(separator: "\n")
    }
}

/// Preferences > Workspace Preferences… (DL7), the parts this app has: insertion point and empty
/// slot thickness, and the selection, background and empty slot colors. Defaults: Small, and the
/// docs' colors (selection aqua, background white, empty slots green) in this app's shades.
public struct WorkspacePreferences: Codable, Equatable, Sendable {
    public enum Thickness: String, Codable, CaseIterable, Sendable {
        case small, medium, large
        /// Screen points (best guess, not verified on 6.7h: the docs give the names only).
        public var points: CGFloat { self == .small ? 1 : self == .medium ? 2 : 3 }
        public var title: String { rawValue.capitalized }
    }

    public var insertionPoint = Thickness.small
    public var emptySlot = Thickness.small
    public var selectionColor = EquationColor(red: 179, green: 214, blue: 255)
    public var backgroundColor = EquationColor(red: 255, green: 255, blue: 255)
    public var emptySlotColor = EquationColor(red: 0, green: 153, blue: 0)
    /// View > Show All's spaces: gray (DL7) (#234).
    public var spacesColor = EquationColor(red: 128, green: 128, blue: 128)
    /// The ruler's scale (DL7: inches, centimeters, points, picas) (#234).
    public var rulerUnits = RulerUnit.inches
    /// Toolbar size (M5 p.13, #249).
    public var toolbarSize = ToolbarSize.small
    /// Allow TeX language entry from the keyboard (DL7; off by default, best guess) (#249).
    public var allowTeXEntry = false
    public init() {}

    private enum CodingKeys: String, CodingKey {
        case insertionPoint, emptySlot, selectionColor, backgroundColor, emptySlotColor, spacesColor, rulerUnits, toolbarSize
        case allowTeXEntry
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WorkspacePreferences()
        insertionPoint = try c.decodeIfPresent(Thickness.self, forKey: .insertionPoint) ?? d.insertionPoint
        emptySlot = try c.decodeIfPresent(Thickness.self, forKey: .emptySlot) ?? d.emptySlot
        selectionColor = try c.decodeIfPresent(EquationColor.self, forKey: .selectionColor) ?? d.selectionColor
        backgroundColor = try c.decodeIfPresent(EquationColor.self, forKey: .backgroundColor) ?? d.backgroundColor
        emptySlotColor = try c.decodeIfPresent(EquationColor.self, forKey: .emptySlotColor) ?? d.emptySlotColor
        spacesColor = try c.decodeIfPresent(EquationColor.self, forKey: .spacesColor) ?? d.spacesColor
        rulerUnits = try c.decodeIfPresent(RulerUnit.self, forKey: .rulerUnits) ?? d.rulerUnits
        allowTeXEntry = try c.decodeIfPresent(Bool.self, forKey: .allowTeXEntry) ?? d.allowTeXEntry
        toolbarSize = try c.decodeIfPresent(ToolbarSize.self, forKey: .toolbarSize) ?? d.toolbarSize
    }
}

extension EditorSettings {
    static let copyPreferencesKey = "MTRCopyPreferences"
    static let workspacePreferencesKey = "MTRWorkspacePreferences"

    /// Cut and Copy Preferences, kept in user defaults.
    public var copyPreferences: CopyPreferences {
        get { decode(Self.copyPreferencesKey) ?? CopyPreferences() }
    }

    public func setCopyPreferences(_ p: CopyPreferences) { encode(p, Self.copyPreferencesKey) }

    /// Workspace Preferences, kept in user defaults.
    public var workspacePreferences: WorkspacePreferences {
        decode(Self.workspacePreferencesKey) ?? WorkspacePreferences()
    }

    public func setWorkspacePreferences(_ p: WorkspacePreferences) {
        encode(p, Self.workspacePreferencesKey)
        onChange?()
    }

    private func decode<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func encode<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}

// MARK: Functions Recognized

/// Preferences > Functions Recognized… (DM Mac 5.x picture, DL7): the list, a New function
/// field, Add, Remove, Reset (the Factory Settings button), OK, Cancel.
@MainActor
public final class FunctionsRecognizedDialog: DefineDialog, NSTableViewDataSource, NSTableViewDelegate {
    public private(set) var names: [String] = []
    public let table = NSTableView()
    public private(set) var newField: NSTextField!
    public private(set) var addButton: NSButton!
    public private(set) var removeButton: NSButton!

    public init(settings: EditorSettings = .shared) {
        super.init(title: "Functions Recognized", settings: settings, contentHeight: 260, width: 440, hasFields: true)
        factoryButton.title = "Reset"
        applyButton.isHidden = true
        let content = panel.contentView!
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.width = 180
        table.addTableColumn(column)
        table.headerView = nil
        table.setAccessibilityName("Functions Recognized")
        table.dataSource = self
        table.delegate = self
        let scroll = NSScrollView(frame: NSRect(x: 20, y: top - 250, width: 200, height: 250))
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        content.addSubview(scroll)
        _ = label("New function:", frame: NSRect(x: 236, y: top - 20, width: 180, height: 18))
        newField = NSTextField(frame: NSRect(x: 236, y: top - 46, width: 180, height: 22))
        newField.setAccessibilityIdentifier("functions.new")
        newField.setAccessibilityName("New function:")
        content.addSubview(newField)
        addButton = NSButton(title: "Add", target: self, action: #selector(addPressed(_:)))
        addButton.frame = NSRect(x: 232, y: top - 80, width: 90, height: 30)
        removeButton = NSButton(title: "Remove", target: self, action: #selector(removePressed(_:)))
        removeButton.frame = NSRect(x: 232, y: top - 112, width: 90, height: 30)
        [addButton, removeButton].forEach { content.addSubview($0!) }
    }


    func show(_ list: [String]) {
        names = list.sorted()
        table.reloadData()
    }

    override func fill() { show(settings.functionNamesForNewEquations) }
    override func fillFactory() { show(AutoStyle.functionNames) }

    private var newName: String { newField.stringValue.trimmingCharacters(in: .whitespaces) }

    private var newNameProblem: FieldProblem? {
        AutoStyle.isValidFunctionName(newName) ? nil
            : FieldProblem(field: newField, message: "New function: type 1 to 15 Latin letters, for example erf.")
    }

    /// Adds the name in the New function field (1 to 15 letters). False: not a valid name.
    @discardableResult
    public func addNewFunction() -> Bool {
        guard accepted(newNameProblem) else { return false }
        if !names.contains(newName) { show(names + [newName]) }
        newField.stringValue = ""
        return true
    }

    /// OK with a name still in the field: it is added too (#505).
    override func problem() -> FieldProblem? { newName.isEmpty ? nil : newNameProblem }

    /// Removes the selected name.
    public func removeSelected() {
        let row = table.selectedRow
        guard names.indices.contains(row) else { NSSound.beep(); return }
        names.remove(at: row)
        table.reloadData()
    }

    @objc func addPressed(_ sender: Any?) { addNewFunction() }
    @objc func removePressed(_ sender: Any?) { removeSelected() }

    public override func apply() {
        if !newName.isEmpty { addNewFunction() }
        settings.setFunctionNames(names)
    }

    public func numberOfRows(in tableView: NSTableView) -> Int { names.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        NSTextField(labelWithString: names[row])
    }
}

// MARK: Cut and Copy Preferences

@MainActor
public final class CutCopyPreferencesDialog: DefineDialog {
    public let equationRadio = NSButton(radioButtonWithTitle: "Equation object (picture with the equation data)", target: nil, action: nil)
    public let translationRadio = NSButton(radioButtonWithTitle: "MathML or TeX:", target: nil, action: nil)
    public let translatorPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    public let includeNameBox = NSButton(checkboxWithTitle: "Include translator name in translation", target: nil, action: nil)
    public let includeDataBox = NSButton(checkboxWithTitle: "Include equation data in translation", target: nil, action: nil)

    public init(settings: EditorSettings = .shared) {
        super.init(title: "Cut and Copy Preferences", settings: settings, contentHeight: 140, width: 460)
        applyButton.isHidden = true
        let content = panel.contentView!
        translatorPopup.addItems(withTitles: ["LaTeX", "MathML"])
        translatorPopup.setAccessibilityName(translationRadio.title)
        let rows: [(NSView, CGFloat, CGFloat)] = [(equationRadio, 20, 400), (translationRadio, 20, 130),
                                                  (includeNameBox, 40, 380), (includeDataBox, 40, 380)]
        for (i, (v, x, w)) in rows.enumerated() {
            v.frame = NSRect(x: x, y: top - CGFloat(i + 1) * 30, width: w, height: 22)
            content.addSubview(v)
        }
        translatorPopup.frame = NSRect(x: 160, y: top - 60, width: 140, height: 24)
        content.addSubview(translatorPopup)
        for r in [equationRadio, translationRadio] {
            r.target = self
            r.action = #selector(radioChanged(_:))
        }
    }

    @objc func radioChanged(_ sender: NSButton) {
        equationRadio.state = sender === equationRadio ? .on : .off
        translationRadio.state = sender === translationRadio ? .on : .off
    }

    func show(_ p: CopyPreferences) {
        equationRadio.state = p.format == .equation ? .on : .off
        translationRadio.state = p.format == .equation ? .off : .on
        translatorPopup.selectItem(withTitle: p.format == .mathML ? "MathML" : "LaTeX")
        includeNameBox.state = p.includeTranslatorName ? .on : .off
        includeDataBox.state = p.includeEquationData ? .on : .off
    }

    override func fill() { show(settings.copyPreferences) }
    override func fillFactory() { show(CopyPreferences()) }

    public var shown: CopyPreferences {
        var p = CopyPreferences()
        p.format = equationRadio.state == .on ? .equation : translatorPopup.titleOfSelectedItem == "MathML" ? .mathML : .latex
        p.includeTranslatorName = includeNameBox.state == .on
        p.includeEquationData = includeDataBox.state == .on
        return p
    }

    public override func apply() { settings.setCopyPreferences(shown) }
}

// MARK: Workspace Preferences

@MainActor
public final class WorkspacePreferencesDialog: DefineDialog {
    public let insertionPointPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    public let emptySlotPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    public let selectionWell = NSColorWell(frame: .zero)
    public let backgroundWell = NSColorWell(frame: .zero)
    public let emptySlotWell = NSColorWell(frame: .zero)
    public let spacesWell = NSColorWell(frame: .zero)
    public let rulerUnitsPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    public let toolbarSizePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    public let texEntryBox = NSButton(checkboxWithTitle: "Allow TeX language entry from the keyboard", target: nil, action: nil)

    public init(settings: EditorSettings = .shared) {
        super.init(title: "Workspace Preferences", settings: settings, contentHeight: 280, width: 440)
        toolbarSizePopup.addItems(withTitles: ToolbarSize.allCases.map(\.title))
        rulerUnitsPopup.addItems(withTitles: RulerUnit.allCases.map(\.title))
        applyButton.isHidden = true
        let content = panel.contentView!
        for p in [insertionPointPopup, emptySlotPopup] {
            p.addItems(withTitles: WorkspacePreferences.Thickness.allCases.map(\.title))
        }
        let rows: [(String, NSView)] = [("Toolbar size:", toolbarSizePopup), ("Insertion point thickness:", insertionPointPopup),
                                        ("Empty slot thickness:", emptySlotPopup), ("Selection color:", selectionWell),
                                        ("Background color:", backgroundWell), ("Empty slot color:", emptySlotWell),
                                        ("Spaces color:", spacesWell), ("Ruler units:", rulerUnitsPopup)]
        for (i, (title, v)) in rows.enumerated() {
            let y = top - CGFloat(i + 1) * 30
            _ = label(title, frame: NSRect(x: 20, y: y + 3, width: 190, height: 18))
            v.setAccessibilityName(title)
            v.frame = NSRect(x: 216, y: y, width: v is NSColorWell ? 50 : 140, height: 24)
            content.addSubview(v)
        }
        texEntryBox.frame = NSRect(x: 18, y: top - CGFloat(rows.count + 1) * 30, width: 400, height: 22)
        content.addSubview(texEntryBox)
    }

    func show(_ p: WorkspacePreferences) {
        insertionPointPopup.selectItem(withTitle: p.insertionPoint.title)
        emptySlotPopup.selectItem(withTitle: p.emptySlot.title)
        selectionWell.color = Self.nsColor(p.selectionColor)
        backgroundWell.color = Self.nsColor(p.backgroundColor)
        emptySlotWell.color = Self.nsColor(p.emptySlotColor)
        spacesWell.color = Self.nsColor(p.spacesColor)
        rulerUnitsPopup.selectItem(withTitle: p.rulerUnits.title)
        texEntryBox.state = p.allowTeXEntry ? .on : .off
        toolbarSizePopup.selectItem(withTitle: p.toolbarSize.title)
    }

    static func nsColor(_ c: EquationColor) -> NSColor {
        NSColor(srgbRed: CGFloat(c.red) / 255, green: CGFloat(c.green) / 255, blue: CGFloat(c.blue) / 255, alpha: 1)
    }

    override func fill() { show(settings.workspacePreferences) }
    override func fillFactory() { show(WorkspacePreferences()) }

    public var shown: WorkspacePreferences {
        var p = WorkspacePreferences()
        let all = WorkspacePreferences.Thickness.allCases
        p.insertionPoint = all[max(insertionPointPopup.indexOfSelectedItem, 0)]
        p.emptySlot = all[max(emptySlotPopup.indexOfSelectedItem, 0)]
        p.selectionColor = ColorMenu.rgb(selectionWell.color)
        p.backgroundColor = ColorMenu.rgb(backgroundWell.color)
        p.emptySlotColor = ColorMenu.rgb(emptySlotWell.color)
        p.spacesColor = ColorMenu.rgb(spacesWell.color)
        p.rulerUnits = RulerUnit.allCases[max(rulerUnitsPopup.indexOfSelectedItem, 0)]
        p.allowTeXEntry = texEntryBox.state == .on
        p.toolbarSize = ToolbarSize.allCases[max(toolbarSizePopup.indexOfSelectedItem, 0)]
        return p
    }

    public override func apply() { settings.setWorkspacePreferences(shown) }
}

// MARK: Recent preference files (#234)

extension EditorSettings {
    static let recentPreferencesKey = "MTRRecentPreferenceFiles"
    /// The Preferences menu lists up to 4 recent preference files (M5 p.102, MN7).
    public static let recentPreferencesLimit = 4

    /// Paths of the preference files saved or loaded last, newest first.
    public var recentPreferenceFiles: [String] {
        defaults.stringArray(forKey: Self.recentPreferencesKey) ?? []
    }

    public func noteRecentPreferenceFile(_ url: URL) {
        let list = [url.path] + recentPreferenceFiles.filter { $0 != url.path }
        defaults.set(Array(list.prefix(Self.recentPreferencesLimit)), forKey: Self.recentPreferencesKey)
    }

    /// A file that is not there any more (#576).
    func forgetRecentPreferenceFile(_ url: URL) {
        defaults.set(recentPreferenceFiles.filter { $0 != url.path }, forKey: Self.recentPreferencesKey)
    }
}

/// Fills the end of the Preferences menu with the recent preference files each time it opens.
@MainActor
public final class RecentPreferencesMenu: NSObject, NSMenuDelegate {
    let settings: EditorSettings
    /// The menu's items before the recent files (kept as they are).
    var fixedCount: Int?

    public init(settings: EditorSettings = .shared) {
        self.settings = settings
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        let fixed = fixedCount ?? menu.items.count
        fixedCount = fixed
        while menu.items.count > fixed { menu.removeItem(at: fixed) }
        let files = settings.recentPreferenceFiles
        guard !files.isEmpty else { return }
        menu.addItem(.separator())
        for path in files {
            let item = menu.addItem(withTitle: (path as NSString).lastPathComponent,
                                    action: #selector(EditorWindowController.loadRecentPreferences(_:)), keyEquivalent: "")
            item.representedObject = path
            item.toolTip = path
        }
    }
}
