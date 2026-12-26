// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore

extension EditorSettings {
    static let keyCustomizationKey = "MTRKeyCustomization"

    /// Customize Keyboard's changes (#234), kept in user defaults. The first read of what 0.2.1 kept converts it, with
    /// the keyboard layout in use at that time.
    public var keyCustomization: KeyCustomization {
        guard let data = defaults.data(forKey: Self.keyCustomizationKey),
              let k = try? JSONDecoder().decode(KeyCustomization.self, from: data) else { return KeyCustomization() }
        guard k.version == nil else { return k }
        let converted = k.converted(on: .current)
        keep(converted)
        return converted
    }

    public func setKeyCustomization(_ k: KeyCustomization) {
        keep(k)
        onChange?()
    }

    private func keep(_ k: KeyCustomization) {
        var k = k
        k.version = KeyCustomization.currentVersion
        if k.isEmpty { defaults.removeObject(forKey: Self.keyCustomizationKey) } else {
            defaults.set(try? JSONEncoder().encode(k), forKey: Self.keyCustomizationKey)
        }
    }

    /// The editor's key table: the standard one with the user's keys.
    public var keyTable: KeyBindingTable { KeyBindingTable.standard.customized(with: keyCustomization) }
}

/// Records the keys pressed while it has the focus: up to two strokes (a prefix, then a key), as the
/// key table writes them (#507). Delete clears it, and Tab leaves it.
@MainActor
public final class ShortcutField: NSView {
    public private(set) var strokes: [KeyStroke] = [] {
        didSet {
            needsDisplay = true
            onChange?()
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }
    public var onChange: (() -> Void)?
    /// The editor's key table.
    var table: () -> KeyBindingTable = { .standard }
    /// The keys behind `strokes`.
    private var inputs: [KeyInput] = []
    static let placeholder = "Press the new keys"

    public override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.textField)
        setAccessibilityPlaceholderValue(Self.placeholder)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Accessibility (#570)

    /// The keys as words: "Command T, N".
    public override func accessibilityValue() -> Any? { strokes.map(\.spoken).joined(separator: ", ") }
    public override func isAccessibilityFocused() -> Bool { window?.firstResponder === self }
    public override func setAccessibilityFocused(_ focused: Bool) { if focused { window?.makeFirstResponder(self) } }

    public override var acceptsFirstResponder: Bool { true }

    public func set(_ s: [KeyStroke]) {
        inputs = []
        strokes = Array(s.prefix(2))
    }

    public override func keyDown(with event: NSEvent) {
        // Tab and Shift+Tab leave the field, as in each dialog (#581). Reset Selection brings a shortcut with Tab back.
        if event.keyCode == KeyCodes.tab, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) {
            if event.modifierFlags.contains(.shift) { window?.selectKeyView(preceding: self) } else { window?.selectKeyView(following: self) }
            return
        }
        if event.keyCode == 51 /* Delete */, event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            set([])
            return
        }
        inputs = inputs.count == 1 ? inputs + [KeyInput(event)] : [KeyInput(event)]
        strokes = table().strokes(for: inputs)
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.type == .keyDown else { return false }
        keyDown(with: event)
        return true
    }

    public override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }

    // The focus ring (#580): AppKit draws it around this shape while the field has the keyboard.
    public override var focusRingMaskBounds: NSRect { bounds }
    public override func drawFocusRingMask() { bounds.fill() }

    public override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setStroke()
        NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
        let text = strokes.isEmpty ? Self.placeholder : PaletteShortcuts.format(strokes)
        NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: strokes.isEmpty ? NSColor.secondaryLabelColor : NSColor.labelColor,
        ]).draw(at: NSPoint(x: 6, y: 4))
    }
}

private extension KeyStroke {
    /// "Control Shift Left Arrow".
    var spoken: String {
        let names: [(Modifiers, String)] = [(.control, "Control"), (.option, "Option"), (.shift, "Shift"), (.command, "Command")]
        let arrows = ["←": "Left Arrow", "→": "Right Arrow", "↑": "Up Arrow", "↓": "Down Arrow"]
        let name = KeyStroke([], key).description
        return (names.filter { modifiers.contains($0.0) }.map(\.1) + [arrows[name] ?? name]).joined(separator: " ")
    }
}

/// Preferences > Customize Keyboard… (DL7; DM Mac 5.x picture): the commands by category, a
/// description, "Enter new shortcut key(s)", "Assigned to:", "Current keys", Assign, Remove,
/// Reset Selection, Reset All, Close (no Cancel: each change is kept at once). The 6.x command
/// tree is a category popup over the command list here.
@MainActor
public final class CustomizeKeyboardDialog: DefineDialog, NSTableViewDataSource, NSTableViewDelegate {
    public let categoryPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    public let table = NSTableView()
    public let descriptionLabel = NSTextField(wrappingLabelWithString: "")
    public let shortcutField = ShortcutField(frame: .zero)
    public let assignedToLabel = NSTextField(labelWithString: "")
    public let currentKeysPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let entries = KeyboardCommands.all
    private let menu = MainMenu.make()
    private var shown: [KeyboardCommands.Entry] = []
    public private(set) var selectedCommand: EditorCommand?

    public init(settings: EditorSettings) {
        super.init(title: "Customize Keyboard", settings: settings, contentHeight: 300, width: 560)
        okButton.title = "Close"
        hideCancel()
        applyButton.isHidden = true
        factoryButton.title = "Reset All"
        let content = panel.contentView!
        categoryPopup.addItems(withTitles: KeyboardCommands.categories.filter { c in entries.contains { $0.category == c } })
        categoryPopup.frame = NSRect(x: 20, y: top - 26, width: 240, height: 24)
        categoryPopup.setAccessibilityName("Category")
        categoryPopup.target = self
        categoryPopup.action = #selector(categoryChanged(_:))
        content.addSubview(categoryPopup)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.width = 220
        table.addTableColumn(column)
        table.headerView = nil
        table.setAccessibilityName("Commands")
        table.dataSource = self
        table.delegate = self
        let scroll = NSScrollView(frame: NSRect(x: 20, y: top - 296, width: 240, height: 262))
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        content.addSubview(scroll)
        let x: CGFloat = 276
        descriptionLabel.frame = NSRect(x: x, y: top - 56, width: 264, height: 50)
        content.addSubview(descriptionLabel)
        _ = label("Current keys:", frame: NSRect(x: x, y: top - 82, width: 264, height: 18))
        currentKeysPopup.frame = NSRect(x: x, y: top - 108, width: 170, height: 24)
        currentKeysPopup.setAccessibilityName("Current keys:")
        content.addSubview(currentKeysPopup)
        let remove = NSButton(title: "Remove", target: self, action: #selector(removePressed(_:)))
        remove.frame = NSRect(x: x + 176, y: top - 110, width: 88, height: 30)
        content.addSubview(remove)
        _ = label("Enter new shortcut key(s):", frame: NSRect(x: x, y: top - 140, width: 264, height: 18))
        shortcutField.frame = NSRect(x: x, y: top - 166, width: 170, height: 24)
        shortcutField.setAccessibilityName("Enter new shortcut key(s):")
        shortcutField.table = { [settings] in settings.keyTable }
        shortcutField.onChange = { [weak self] in self?.updateAssignedTo() }
        content.addSubview(shortcutField)
        let assign = NSButton(title: "Assign", target: self, action: #selector(assignPressed(_:)))
        assign.frame = NSRect(x: x + 176, y: top - 168, width: 88, height: 30)
        content.addSubview(assign)
        assignedToLabel.maximumNumberOfLines = 3
        assignedToLabel.lineBreakMode = .byWordWrapping
        assignedToLabel.frame = NSRect(x: x, y: top - 218, width: 264, height: 48)
        content.addSubview(assignedToLabel)
        let reset = NSButton(title: "Reset Selection", target: self, action: #selector(resetPressed(_:)))
        reset.frame = NSRect(x: x - 4, y: top - 248, width: 150, height: 30)
        content.addSubview(reset)
        showCategory()
    }

    // MARK: Selection

    private func showCategory() {
        let c = categoryPopup.titleOfSelectedItem ?? ""
        shown = entries.filter { $0.category == c }
        table.reloadData()
    }

    @objc func categoryChanged(_ sender: Any?) { showCategory() }

    /// Selects a command (its category and row).
    public func select(_ command: EditorCommand) {
        guard let e = entries.first(where: { $0.command == command }) else { return }
        categoryPopup.selectItem(withTitle: e.category)
        showCategory()
        if let row = shown.firstIndex(of: e) { table.selectRowIndexes([row], byExtendingSelection: false) }
        selectedCommand = command
        refresh()
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        guard shown.indices.contains(table.selectedRow) else { return }
        selectedCommand = shown[table.selectedRow].command
        refresh()
    }

    private func sequences(of command: EditorCommand) -> [[KeyStroke]] {
        settings.keyTable.bindings.filter { $0.command == command }.map(\.sequence)
    }

    /// The selected command's keys, as the menus write them.
    public var currentKeys: [String] {
        selectedCommand.map { sequences(of: $0).map(PaletteShortcuts.format) } ?? []
    }

    private func refresh() {
        let e = entries.first { $0.command == selectedCommand }
        descriptionLabel.stringValue = e.map { "\($0.category): \($0.name)" } ?? ""
        currentKeysPopup.removeAllItems()
        currentKeysPopup.addItems(withTitles: currentKeys)
        updateAssignedTo()
    }

    private func updateAssignedTo() {
        assignedToLabel.textColor = .labelColor
        assignedToLabel.stringValue = shortcutField.strokes.isEmpty ? "" : "Assigned to: \(use.map(describe) ?? "(none)")"
    }

    /// What the entered keys do now.
    private var use: KeyUse? { settings.keyTable.use(of: shortcutField.strokes, menu: menu) }

    /// What `key` starts now, with one shortcut as an example. Nil: it is not a first key.
    private func firstKeyUse(_ key: KeyStroke) -> String? {
        let table = settings.keyTable
        if let example = table.bindings.first(where: { $0.sequence.count > 1 && $0.sequence[0] == key }) {
            return "\(describe(.prefix)), such as \(PaletteShortcuts.format(example.sequence))"
        }
        if key == table.greekPrefix { return describe(.greekPrefix) }
        return table.oneShots[key].map { describe(.oneShot($0)) }
    }

    private func describe(_ use: KeyUse) -> String {
        switch use {
        case .command(.greekCharacter(let c)): "Greek letter \(c)"
        case .command(let c): entries.first { $0.command == c }?.name ?? KeyboardCommands.fallbackName(c)
        case .prefix: "the first key of other shortcuts"
        case .greekPrefix: "Greek letter (then a letter)"
        case .oneShot(let style): "\(style.displayName) (then one key)"
        case .menu(let title, _): title.map { "\($0) (menu)" } ?? "a command of the menu"
        case .cancel: "Cancel the shortcut"
        case .firstKey(let key, let use): "\(describe(use)), by \(key) alone"
        }
    }

    // MARK: Actions

    /// The keys in "Enter new shortcut key(s)".
    public func enterShortcut(_ strokes: [KeyStroke]) { shortcutField.set(strokes) }

    public func selectCurrentKey(_ title: String) { currentKeysPopup.selectItem(withTitle: title) }

    /// Assign: the entered keys to the selected command (kept at once).
    public func assign() {
        guard let c = selectedCommand, let first = shortcutField.strokes.first else { AlertSound.play(); return }
        // A key such as a letter types (#567). Shift+Space can go back to Zero space, which has it in the standard table.
        guard first.canStartShortcut || KeyCustomization.owner(of: shortcutField.strokes, in: .standard) == c else {
            AlertSound.play()
            assignedToLabel.textColor = .systemRed
            assignedToLabel.stringValue = "\(first) cannot be the first key. Use a key with ⌘ or ⌃, or a function key."
            return
        }
        // Alone it would stop each two-key shortcut that starts with it (#577).
        if shortcutField.strokes.count == 1, let other = firstKeyUse(first) {
            AlertSound.play()
            assignedToLabel.textColor = .systemRed
            assignedToLabel.stringValue = "\(first) is \(other). Use a different key."
            return
        }
        // The editor would never get these keys (#507).
        if let use, use.blocksAssign {
            AlertSound.play()
            assignedToLabel.textColor = .systemRed
            assignedToLabel.stringValue = switch use {
            case .firstKey(let key, let first): "\(key) alone is \(describe(first)). Use a different first key."
            case .cancel: "\(shortcutField.strokes[1]) cancels a shortcut after its first key. Use a different second key."
            default: "\(shortcutField.strokes.first(where: \.isMenuCommand) ?? first) is always \(describe(use)). Use a different key."
            }
            return
        }
        var k = settings.keyCustomization
        k.assign(shortcutField.strokes, to: c)
        settings.setKeyCustomization(k)
        shortcutField.set([])
        refresh()
    }

    /// Remove: the key selected in Current keys.
    public func removeKey() {
        guard let c = selectedCommand, let title = currentKeysPopup.titleOfSelectedItem,
              let seq = sequences(of: c).first(where: { PaletteShortcuts.format($0) == title }) else { AlertSound.play(); return }
        var k = settings.keyCustomization
        k.remove(seq, from: c)
        settings.setKeyCustomization(k)
        refresh()
    }

    /// Reset Selection: the selected command's standard keys. The dialog says which other commands lost or got a key.
    public func resetSelection() {
        guard let c = selectedCommand else { return }
        let before = settings.keyTable.bindings
        var k = settings.keyCustomization
        k.reset(c)
        settings.setKeyCustomization(k)
        refresh()
        let after = settings.keyTable.bindings
        func changes(_ a: [KeyBinding], _ b: [KeyBinding], _ text: (_ keys: String, _ name: String) -> String) -> [String] {
            a.filter { $0.command != c && !b.contains($0) }
                .map { text(PaletteShortcuts.format($0.sequence), describe(.command($0.command))) }
        }
        let changed = changes(before, after) { "\($0) was taken from \($1)." } + changes(after, before) { "\($1) has \($0) again." }
        if !changed.isEmpty {
            assignedToLabel.textColor = .labelColor
            assignedToLabel.stringValue = changed.joined(separator: " ")
        }
    }

    @objc func assignPressed(_ sender: Any?) { assign() }
    @objc func removePressed(_ sender: Any?) { removeKey() }
    @objc func resetPressed(_ sender: Any?) { resetSelection() }

    /// Reset All (the Factory Settings button).
    override func fillFactory() {
        settings.setKeyCustomization(KeyCustomization())
        refresh()
    }

    public func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        NSTextField(labelWithString: shown[row].name)
    }
}
