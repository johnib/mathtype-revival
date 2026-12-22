// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathLayout
import Testing
@testable import EditorUI

@MainActor
private func submenu(_ title: String) throws -> NSMenu {
    try #require(MainMenu.make().item(withTitle: title)?.submenu)
}

@MainActor
private func view(_ text: String = "") -> EquationView {
    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
    if !text.isEmpty { v.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }
    return v
}

@MainActor
private func type(_ v: EquationView, _ text: String) {
    v.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
}

/// A fresh settings store on its own defaults suite.
@MainActor
private func freshSettings(_ name: String = #function) -> EditorSettings {
    EditorSettings(defaults: testDefaults(name))
}

// MARK: Menus and shortcuts

/// Makes editor windows: offscreen, and none may stay visible (#86).
@Suite(.noVisibleWindows, .ownDefaults) struct StyleSizeMenuTests {}

extension StyleSizeMenuTests {

@MainActor
@Test func styleMenuItemsAndShortcutsFollowTheSpec() throws {
    let m = try submenu("Style")
    #expect(m.items.filter { !$0.isSeparatorItem }.map(\.title) ==
        ["Math", "Text", "Function", "Variable", "Greek", "Vector-Matrix", "User 1", "User 2", "Other…", "Define…"])
    func key(_ t: String) -> (String, NSEvent.ModifierFlags)? {
        m.item(withTitle: t).map { ($0.keyEquivalent, $0.keyEquivalentModifierMask) }
    }
    #expect(key("Math")! == ("=", [.command, .shift]))
    #expect(key("Text")! == ("e", [.command, .shift]))
    #expect(key("Function")! == ("f", [.command, .shift]))
    #expect(key("Variable")! == ("v", [.command, .shift]))
    #expect(key("Greek")! == ("g", [.command, .shift]))
    #expect(key("Vector-Matrix")! == ("b", [.command, .shift]))
}

@MainActor
@Test func sizeMenuItemsAndSmallerLargerKeys() throws {
    let m = try submenu("Size")
    #expect(m.items.filter { !$0.isSeparatorItem }.map(\.title) ==
        ["Full", "Subscript", "Sub-subscript", "Symbol", "Sub-symbol", "User 1", "User 2", "Other…",
         "Smaller", "Larger", "Reset Smaller/Larger", "Define…"])
    #expect(m.item(withTitle: "Smaller")?.keyEquivalent == "<")
    #expect(m.item(withTitle: "Larger")?.keyEquivalent == ">")
    #expect(m.item(withTitle: "Larger")?.keyEquivalentModifierMask == [.command])
    let format = try submenu("Format")
    #expect(format.item(withTitle: "Define Spacing…")?.action == #selector(EditorWindowController.defineSpacing(_:)))
}

/// The menu shows the same shortcut the key table runs, for each style.
@MainActor
@Test func styleMenuShortcutsMatchTheKeyTable() throws {
    let names: [String: EditorCommand.StyleName] = [
        "Math": .math, "Text": .text, "Function": .function, "Variable": .variable, "Greek": .greek,
        "Vector-Matrix": .vectorMatrix, "User 1": .user1, "User 2": .user2,
    ]
    let m = try submenu("Style")
    for (title, name) in names {
        let item = try #require(m.item(withTitle: title))
        let binding = try #require(KeyBindingTable.standard.bindings.first { $0.command == .style(name) })
        var mods = KeyStroke.Modifiers(item.keyEquivalentModifierMask)
        var key = item.keyEquivalent
        if key == "=" && mods.contains(.shift) { key = "+"; mods.remove(.shift) } // Shift+= types "+"
        let stroke = KeyCodes.letters[Character(key)] != nil ? KeyStroke.letter(Character(key), mods) : .char(key, mods)
        #expect(binding.sequence == [stroke], "\(title)")
        // The menu item and the shortcut pick the same style.
        #expect(StyleSizeMenus.styles[item.tag].0 == StyleSizeMenus.choice(for: name), "\(title)")
    }
}

@MainActor
@Test func styleShortcutsRunThroughTheKeyHandlerToTheView() {
    let v = view("x")
    let h = EditorKeyHandler()
    let cmd = h.handle(Keys.letter("e", [.command, .shift])).command
    #expect(cmd == .style(.text))
    v.perform(cmd!)
    type(v, "a b")
    #expect(v.state.equation.linearText == "xa b")
    #expect(v.state.currentSlot.items.compactMap(\.char?.style) == [.text, .text, .text])
}

// MARK: Check marks

@MainActor
@Test func styleAndSizeMenusCheckTheCurrentChoice() throws {
    let v = view("ab")
    let style = try submenu("Style"), size = try submenu("Size")
    func checked(_ m: NSMenu) -> [String] {
        m.items.filter { _ = v.validateMenuItem($0); return $0.state == .on }.map(\.title)
    }
    #expect(checked(style) == ["Math"])
    #expect(checked(size) == ["Full"])
    v.perform(.style(.variable))
    #expect(checked(style) == ["Variable"])
    // A selection shows its own style and size.
    v.perform(.selectLeft)
    v.applyStyle(.style(.function))
    v.applySize(.role(.user1))
    #expect(checked(style) == ["Function"])
    #expect(checked(size) == ["User 1"])
}

// MARK: Size steps, Greek one-shot, spaces

@MainActor
@Test func smallerAndLargerChangeTheLaidOutSize() {
    let v = view("x")
    v.perform(.selectLeft)
    let before = v.row.runs[0].font
    v.perform(EditorCommand.smaller)
    v.perform(EditorCommand.smaller)
    #expect(CTFontGetSize(v.row.runs[0].font) == CTFontGetSize(before) - 2)
    v.perform(EditorCommand.larger)
    #expect(CTFontGetSize(v.row.runs[0].font) == CTFontGetSize(before) - 1)
}

@MainActor
@Test func greekOneShotInsertsInGreekStyleAndKeepsTheTypingStyle() {
    let v = view()
    v.perform(.style(.text))
    v.perform(EditorCommand.greekCharacter("α"))
    type(v, "a")
    let chars = v.state.currentSlot.items.compactMap(\.char)
    #expect(chars.map { String(Character($0.scalar)) } == ["α", "a"])
    #expect(chars.map(\.style) == [.lcGreek, .text])
    v.perform(EditorCommand.greekCharacter("Ω"))
    #expect(v.state.currentSlot.items.last?.char?.style == .ucGreek)
}

@MainActor
@Test func thinAndThickSpacesWidenTheEquation() {
    let a = view("ab"), b = view("a"), c = view("a")
    b.perform(EditorCommand.thinSpace); type(b, "b")
    c.perform(EditorCommand.thickSpace); type(c, "b")
    let em = 12.0
    #expect(abs((b.row.width - a.row.width) - em / 6) < 0.6)
    #expect(abs((c.row.width - a.row.width) - em / 3) < 0.6)
    #expect(b.state.currentSlot.items[1].char == Char(MathSpace.thin, style: .text))
}

/// #90: every MathType space has its own width: 0, 1 pt, 1/6, 1/3 and 1 em.
@MainActor
@Test func everySpaceHasItsMathTypeWidth() {
    let a = view("ab")
    let cases: [(EditorCommand, Unicode.Scalar, Double)] = [
        (.zeroSpace, MathSpace.zero, 0), (.onePointSpace, MathSpace.onePoint, 1),
        (.thinSpace, MathSpace.thin, 2), (.thickSpace, MathSpace.thick, 4), (.emSpace, MathSpace.em, 12),
    ]
    for (command, scalar, width) in cases {
        let v = view("a")
        #expect(v.perform(command), "\(command)")
        type(v, "b")
        #expect(v.state.currentSlot.items[1].char == Char(scalar, style: .text), "\(command)")
        #expect(abs((v.row.width - a.row.width) - width) < 0.01, "\(command): \(v.row.width - a.row.width)")
    }
    // The 1-point space stays 1 pt in a subscript; the em space follows the size.
    let s = view("x")
    s.perform(EditorCommand.subscript)
    type(s, "a"); s.perform(EditorCommand.onePointSpace); type(s, "b")
    let s0 = view("x"); s0.perform(EditorCommand.subscript); type(s0, "ab")
    #expect(abs((s.row.width - s0.row.width) - 1) < 0.01)
}

// MARK: Status bar

@MainActor
@Test func statusBarShowsStyleNameAndSizeValue() {
    let v = view("x")
    let t = SizeTable()
    func status() -> String { StatusText.make(state: v.state, zoom: 2, sizes: t) }
    #expect(status() == "Style: Variable    Size: Full = 12    Zoom: 200%    Color: ■ Black")
    v.perform(.style(.text))
    #expect(status().hasPrefix("Style: Text    Size: Full = 12 "))
    v.applySize(.role(.sub))
    #expect(status().hasPrefix("Style: Text    Size: Subscript = 7 "))
    v.perform(EditorCommand.larger)
    #expect(status().hasPrefix("Style: Text    Size: Subscript = 8 "))
    v.applySize(.other(10.5))
    #expect(status().hasPrefix("Style: Text    Size: Other = 10.5 "))
    v.perform(.style(.greek))
    #expect(status().hasPrefix("Style: Greek "))
}

/// #428: with a selection, the status bar shows the selection's style and size, not those of
/// the item before it.
@MainActor
@Test func statusBarShowsTheSelectionsStyleAndSize() {
    let v = view("a+g")
    func status() -> String { StatusText.make(state: v.state, zoom: 2, sizes: SizeTable()) }
    v.perform(EditCommand.selectLeft) // g
    #expect(status().hasPrefix("Style: Variable    Size: Full = 12 "), "\(status())")
    v.applySize(.role(.sub))
    // As in the issue: Right, then Shift+Left selects g again.
    v.perform(EditCommand.moveRight); v.perform(EditCommand.selectLeft)
    #expect(v.state.selection == 2..<3)
    #expect(status().hasPrefix("Style: Variable    Size: Subscript = 7 "), "\(status())")
    // The + before g, selected: Symbol at Full.
    v.perform(EditCommand.moveRight); v.perform(EditCommand.moveLeft)
    v.perform(EditCommand.selectLeft)
    #expect(status().hasPrefix("Style: Symbol    Size: Full = 12 "), "\(status())")
}

/// #596: a selected template shows the size of what is in it, that of the first character, as for letters.
@MainActor
@Test func statusBarShowsTheSizeInsideASelectedTemplate() {
    func status(_ items: [Item], _ selection: Range<Int>) -> String {
        var s = EditorState(equation: Equation(root: Slot(items: items)))
        s.select(from: Cursor(index: selection.lowerBound), to: Cursor(index: selection.upperBound))
        return StatusText.make(state: s, zoom: 2, sizes: SizeTable())
    }
    func fraction(_ a: Slot, _ b: Slot) -> Item { .template(Template(.fraction, [a, b])) }
    let small = Slot(text: "ab"), big = Slot(items: small.items.map { item in
        var c = item.char!
        c.pointSize = 24
        return .char(c)
    })
    #expect(status([fraction(big, big)], 0..<1).contains("Size: Other = 24 "))
    #expect(status([fraction(small, small)], 0..<1).contains("Size: Full = 12 "))
    // More than one size: that of the first character.
    #expect(status([fraction(big, small)], 0..<1).contains("Size: Other = 24 "))
    #expect(status(small.items + [fraction(big, big)], 0..<3).contains("Size: Full = 12 "))
    #expect(status(small.items + [fraction(big, big)], 2..<3).contains("Size: Other = 24 "))
    #expect(status([fraction(Slot(), Slot(items: [fraction(Slot(), big)]))], 0..<1).contains("Size: Other = 24 "), "deeper")
    // The size of the slot in the template, and no character at all.
    let script = Item.template(Template(.superscript, [Slot(text: "n", size: .sub)]))
    #expect(status(small.items + [script], 2..<3).contains("Size: Subscript = 7 "))
    #expect(status([fraction(Slot(), Slot())], 0..<1).contains("Size: Full = 12 "))
}

/// The steps of #596.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func statusBarAfterOtherSizeOnAFraction() {
    let e = EditorDriver()
    e.cmd("f"); e.type("a"); e.press(.tab); e.type("b"); e.cmd("a")
    e.view.applySize(.other(24))
    e.press(.right); e.press(.left, modifiers: .shift)
    e.cmd("a")
    #expect(e.controller.statusLabel.stringValue.contains("Size: Other = 24 "), "\(e.controller.statusLabel.stringValue)")
}

/// #597: the status bar and the check marks of the Style and Size menus look at the same characters, also inside a
/// selected template. The check marks need one style (size) in all of them, as for letters.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theMenusAndTheStatusBarShowWhatIsInsideASelectedTemplate() {
    func slot(_ text: String, _ style: Style? = nil, points: Double? = nil, font: FontChoice? = nil) -> Slot {
        Slot(items: Slot(text: text).items.map { item in
            var c = item.char!
            c.style = style; c.pointSize = points; c.font = font
            return .char(c)
        })
    }
    func fraction(_ a: Slot, _ b: Slot) -> Item { .template(Template(.fraction, [a, b])) }
    /// The start of the status bar, and the items with a check mark, with all of `items` selected.
    func shown(_ items: [Item]) -> [String] {
        let c = EditorWindowController(settings: freshSettings())
        c.equationView.load(Equation(root: Slot(items: items)))
        c.equationView.state.selectAll()
        func checked(_ m: NSMenu) -> [String] {
            m.items.filter { _ = c.validateMenuItem($0); return $0.state == .on }.map(\.title)
        }
        let status = c.statusLabel.stringValue.components(separatedBy: "    ").prefix(2).joined(separator: ", ")
        return [status] + checked(StyleSizeMenus.styleMenu()) + ["|"] + checked(StyleSizeMenus.sizeMenu())
    }
    let text = slot("ab", .text), courier = FontChoice(family: "Courier")
    // As in the issue, and the same as for the letters alone.
    #expect(shown([fraction(text, text)]) == ["Style: Text, Size: Full = 12", "Text", "|", "Full"])
    #expect(shown(text.items) == ["Style: Text, Size: Full = 12", "Text", "|", "Full"])
    #expect(shown([fraction(slot("ab"), slot("c"))]) == ["Style: Variable, Size: Full = 12", "Math", "|", "Full"])
    #expect(shown(text.items + [fraction(text, Slot(items: [fraction(text, text)]))]) == ["Style: Text, Size: Full = 12", "Text", "|", "Full"], "deeper")
    // A name of a function is read in its own slot.
    #expect(shown([fraction(slot("sin"), slot("x"))]) == ["Style: Function, Size: Full = 12", "Math", "|", "Full"])
    let other = slot("a", .text, points: 24, font: courier)
    #expect(shown([fraction(other, other)]) == ["Style: Other, Size: Other = 24", StyleSizeMenus.otherStyleTitle, "|", StyleSizeMenus.otherSizeTitle])
    // The size of the slot that the character is in.
    #expect(shown([.template(Template(.superscript, [Slot(items: text.items, size: .sub)]))]) == ["Style: Text, Size: Subscript = 7", "Text", "|", "Subscript"])
    // More than one: the first one in the status bar, and no check mark.
    #expect(shown([fraction(text, slot("c", .variable, points: 24))]) == ["Style: Text, Size: Full = 12", "|"])
    #expect(shown(text.items + slot("c", .variable, points: 24).items) == ["Style: Text, Size: Full = 12", "|"])
    #expect(shown([fraction(Slot(), Slot())]) == ["Style: Math, Size: Full = 12", "|"], "no character")
}

@MainActor
@Test func windowStatusUsesTheDefinedFullSize() {
    let settings = freshSettings()
    var t = settings.sizes
    t.fullPoints = 14
    settings.setSizes(t)
    let c = EditorWindowController(settings: settings)
    #expect(c.statusLabel.stringValue.contains("Size: Full = 14"))
}

// MARK: Dialogs

@MainActor
@Test func defineSizesWritesTheTableAndUserDefaults() throws {
    let settings = freshSettings()
    let c = EditorWindowController(settings: settings)
    let d = DefineSizesDialog(settings: settings)
    d.show(on: nil)
    #expect(d.fields[.full]?.stringValue == "12")
    #expect(d.fields[.sub]?.stringValue == "58")
    #expect(d.incrementField.stringValue == "1")
    d.fields[.full]?.stringValue = "18"
    d.fields[.user1]?.stringValue = "80"
    d.incrementField.stringValue = "2"
    d.pressOK()
    #expect(settings.sizes.fullPoints == 18)
    #expect(settings.sizes.percent[.user1] == 80)
    #expect(settings.sizes.increment == 2)
    // The open editor lays out with the new table.
    #expect(c.equationView.layoutEngine.sizes.fullPoints == 18)
    // Kept in user defaults.
    let again = EditorSettings(defaults: settings.defaults)
    #expect(again.sizes == settings.sizes)
    // Factory Settings fills the factory values; OK saves them.
    let d2 = DefineSizesDialog(settings: settings)
    d2.show(on: nil)
    d2.pressFactorySettings()
    #expect(d2.fields[.full]?.stringValue == "12")
    d2.pressOK()
    #expect(settings.sizes == SizeTable())
}

@MainActor
@Test func defineSpacingWritesTheThirtyDimensions() {
    let settings = freshSettings()
    let d = DefineSpacingDialog(settings: settings)
    d.show(on: nil)
    #expect(d.fields.count == 30)
    #expect(d.fields[.lineSpacing]?.stringValue == "150")
    #expect(d.fields[.subfractionBarThickness]?.stringValue == "2.5")
    d.fields[.fractionBarOverhang]?.stringValue = "20"
    d.pressOK()
    #expect(settings.spacing[.fractionBarOverhang] == 20)
    #expect(settings.spacing[.fenceOverhang] == 8)
    #expect(settings.layout.spacing.fractionBarOverhang == 20)
    #expect(EditorSettings(defaults: settings.defaults).spacing[.fractionBarOverhang] == 20)
}

/// #88: every Define Spacing row the layout has a field for reaches the layout.
@MainActor
@Test func defineSpacingRowsReachTheLayout() throws {
    let settings = freshSettings()
    let values: [(SpacingDimension, KeyPath<Spacing, Double>, Double)] = [
        (.lineSpacing, \.lineSpacing, 300), (.matrixRowSpacing, \.matrixRowSpacing, 250),
        (.matrixColumnSpacing, \.matrixColumnSpacing, 210), (.minimumGap, \.minimumGap, 30),
        (.embellishmentGap, \.embellishmentGap, 40), (.boxStrokeThickness, \.boxStrokeThickness, 15),
        (.strikeThroughThickness, \.strikeThickness, 16), (.fractionBarOverhang, \.fractionBarOverhang, 20),
        (.radicalGapHorizontal, \.radicalHorizontalGap, 21), (.fenceOverhang, \.fenceOverhang, 22),
    ]
    let d = DefineSpacingDialog(settings: settings)
    d.show(on: nil)
    for (dim, _, v) in values { d.fields[dim]?.stringValue = "\(Int(v))" }
    d.pressOK()
    for (dim, field, v) in values { #expect(settings.layout.spacing[keyPath: field] == v, "\(dim)") }

    // End to end: a pile in the editor window gets the new line spacing.
    let c = EditorWindowController(settings: settings)
    let pile = Template(kind: .pile, slots: [Slot(text: "a"), Slot(text: "b")])
    let r = c.equationView.layoutEngine.layout(Equation(root: Slot(items: [.template(pile)])))
    let p0 = SlotPath([.init(item: 0, slot: 0)]), p1 = SlotPath([.init(item: 0, slot: 1)])
    let f0 = try #require(r.frame(for: p0)), f1 = try #require(r.frame(for: p1))
    #expect(abs((f0.origin.y - f1.origin.y) - 300 * settings.sizes.fullPoints / 100) < 0.01)
}

@MainActor
@Test func defineStylesWritesFontsAndTheLayoutUsesThem() throws {
    let settings = freshSettings()
    #expect(settings.fontTable.specs == FontTable.standard.specs) // factory = the standard table
    let d = DefineStylesDialog(settings: settings)
    d.show(on: nil)
    // Factory styles open in Simple (#221); Bold on Text is an Advanced change.
    d.modeChanged(d.advancedButton)
    let text = try #require(d.rows[.text])
    #expect(text.font.titleOfSelectedItem == "Times")
    #expect(d.rows[.variable]?.italic.state == .on)
    text.bold.state = .on
    d.pressOK()
    #expect(settings.styles[.text] == StyleFont("Times", bold: true))
    #expect(settings.fontTable.specs[.text]?.name == "Times-Bold")
    #expect(EditorSettings(defaults: settings.defaults).styles[.text] == StyleFont("Times", bold: true))
    d.show(on: nil)
    d.pressFactorySettings()
    d.pressOK()
    #expect(settings.styles == EditorSettings.factoryStyles)
}

@MainActor
@Test func otherStyleAndSizeApplyToTheSelection() throws {
    let settings = freshSettings()
    let c = EditorWindowController(settings: settings)
    let v = c.equationView
    type(v, "ab")
    v.perform(.selectLeft)
    c.otherSize(nil)
    let ds = try #require(c.openDialog as? OtherSizeDialog)
    // Not a size: beep, and the dialog stays open with the field selected (#93).
    for bad in ["abc", "0"] {
        ds.field.stringValue = bad
        ds.pressOK()
        #expect(c.openDialog === ds, "\(bad)")
        #expect(ds.field.currentEditor() != nil, "\(bad): the field is not selected")
    }
    ds.field.stringValue = "20"
    ds.pressOK()
    #expect(c.openDialog == nil)
    #expect(v.state.currentSlot.items[1].char?.pointSize == 20)
    c.otherStyle(nil)
    let dst = try #require(c.openDialog as? OtherStyleDialog)
    dst.font.selectItem(withTitle: "Courier")
    dst.italic.state = .on
    dst.pressOK()
    #expect(v.state.currentSlot.items[1].char?.font == FontChoice(family: "Courier", italic: true), "\(String(describing: v.state.currentSlot.items[1].char)) \(String(describing: v.state.selection)) \(dst.choice)")
    #expect(v.currentStyleChoice == .other(FontChoice(family: "Courier", italic: true)))
}

// MARK: Window

@MainActor
@Test func windowTitleNamesTheDocumentAndWidthIsCloseToTheReference() {
    #expect(EditorWindowController.title(document: "Report") == "Equation in Report")
    #expect(EditorWindowController.title(document: nil) == "Equation")
    #expect(EditorWindowController.title(document: "  ") == "Equation")
    let c = EditorWindowController(settings: freshSettings())
    c.setDocumentName("Thesis")
    #expect(c.window?.title == "Equation in Thesis")
    let w = c.window!.frame.width
    #expect(abs(w - 516) <= 2, "width \(w)")
}

@MainActor
@Test func rulerSitsBetweenTheToolbarAndTheEquation() throws {
    let c = EditorWindowController(settings: freshSettings())
    let ruler = try #require(c.ruler)
    let toolbar = try #require(c.paletteToolbar)
    #expect(abs(ruler.frame.maxY - toolbar.frame.minY) < 0.5)
    #expect(abs(c.equationScrollView.frame.maxY - ruler.frame.minY) < 0.5)
    #expect(ruler.frame.width == c.window?.contentView?.bounds.width)
    #expect(ruler.zoom == c.equationView.zoom)
    #expect(ruler.originX == c.equationView.margin.x)
}

// MARK: Tab expressions (#44)

@MainActor
@Test func tabExpressionsInsertTheirEquation() {
    let v = view()
    #expect(PaletteRouter.perform(.expression("pythagoras"), on: v))
    #expect(v.state.equation.linearText == "√(a^(2)+b^(2))")
    #expect(v.state.cursor.path == .root && v.state.cursor.index == 1)
    let q = view()
    #expect(PaletteRouter.perform(.expression("quadratic"), on: q))
    #expect(q.state.equation.linearText == "(−b±√(b^(2)−4ac))/(2a)")
    // One undo step.
    q.undo(nil)
    #expect(q.state.equation.root.isEmpty)
}

@MainActor
@Test func everyTabCellInserts() throws {
    // With the M4 templates no tab cell is pending any more.
    let pending = PaletteCatalog.tabs.flatMap { $0.large + $0.small }
        .filter { if case .pending = $0.action { return true }; return false }.map(\.name)
    #expect(pending.isEmpty, "\(pending)")
    // Every .expression id builds.
    for tab in PaletteCatalog.tabs {
        for item in tab.large + tab.small {
            if case .expression(let id) = item.action { #expect(BarExpressions.items(for: id) != nil, "\(id)") }
        }
    }
    // A click on the cell goes through the toolbar.
    let c = EditorWindowController(settings: freshSettings())
    let toolbar = try #require(c.paletteToolbar)
    let half = try #require(toolbar.tabCells.first { $0.item.name == "One half" })
    half.pick()
    #expect(c.equationView.state.equation.linearText == "(1)/(2)")
}

@MainActor
@Test func dialogButtonsDoNotOverlap() {
    let settings = freshSettings()
    let dialogs: [DefineDialog] = [DefineSizesDialog(settings: settings), DefineSpacingDialog(settings: settings),
                                   DefineStylesDialog(settings: settings)]
    for d in dialogs {
        let frames = [d.factoryButton, d.applyButton, d.cancelButton, d.okButton].map { $0!.frame }
        for i in frames.indices { for j in frames.indices where i < j {
            #expect(!frames[i].intersects(frames[j]), "\(d.panel.title) \(i) \(j)")
        } }
        #expect(frames.allSatisfy { d.panel.contentView!.bounds.contains($0) }, "\(d.panel.title)")
    }
}

// MARK: Menus work while the editor window is not key (#57)

/// Opened at launch while another app or a system dialog is in front, the editor window is
/// not key. Style, Size and Format must still be enabled and checked, not all gray.
@MainActor
@Test func styleAndSizeMenusAreEnabledWhenEditorWindowIsNotKey() throws {
    let app = NSApplication.shared
    let saved = app.mainMenu
    defer { app.mainMenu = saved }
    app.mainMenu = MainMenu.make()
    let c = EditorWindowController(host: StandaloneHost(), settings: freshSettings())
    #expect(app.keyWindow !== c.window) // like the issue: no click in the equation yet
    for title in ["Style", "Size", "Format"] {
        let menu = try #require(app.mainMenu?.item(withTitle: title)?.submenu)
        menu.update() // what AppKit runs when the menu opens
        // Line Spacing… is on only in a pile line (#441); this equation is empty.
        for item in menu.items where !item.isSeparatorItem && item.title != MainMenu.lineSpacingTitle {
            #expect(item.isEnabled, "\(title) > \(item.title) is disabled")
        }
    }
    let style = try #require(app.mainMenu?.item(withTitle: "Style")?.submenu)
    #expect(style.item(withTitle: "Math")?.state == .on)
    let size = try #require(app.mainMenu?.item(withTitle: "Size")?.submenu)
    #expect(size.item(withTitle: "Full")?.state == .on)
}

/// Same for Edit (Undo, Copy, Copy as LaTeX / MathML) and File > Update (#63).
@MainActor
@Test func editAndFileMenusWorkWhenEditorWindowIsNotKey() throws {
    let app = NSApplication.shared
    let saved = app.mainMenu
    defer { app.mainMenu = saved }
    app.mainMenu = MainMenu.make()
    // A name of its own: named pasteboards are shared by every process (#266).
    let board = NSPasteboard(name: .init("MTRTests.\(#function).\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let c = EditorWindowController(host: StandaloneHost(pasteboard: board), settings: freshSettings())
    type(c.equationView, "x")
    #expect(app.keyWindow !== c.window)
    let edit = try #require(app.mainMenu?.item(withTitle: "Edit")?.submenu)
    let file = try #require(app.mainMenu?.item(withTitle: "File")?.submenu)
    edit.update()
    file.update()
    for title in ["Undo", "Copy", CopyAsText.latexTitle, CopyAsText.mathMLTitle] {
        #expect(edit.item(withTitle: title)?.isEnabled == true, "Edit > \(title) is disabled")
    }
    #expect(edit.item(withTitle: "Redo")?.isEnabled == false) // nothing to redo
    #expect(file.item(withTitle: MainMenu.updateTitle)?.isEnabled == true)

    // The items act on the editor too: Copy as LaTeX fills the pasteboard, Undo removes the x.
    let latex = try #require(edit.item(withTitle: CopyAsText.latexTitle))
    board.clearContents()
    #expect(app.sendAction(latex.action!, to: latex.target, from: latex))
    #expect(board.string(forType: .string) == "x")
    let undo = try #require(edit.item(withTitle: "Undo"))
    #expect(app.sendAction(undo.action!, to: undo.target, from: undo))
    #expect(c.equationView.state.equation.root.items.isEmpty)
}
}

/// #157: every Define Spacing row MathType uses changes the layout; the others say so in the dialog.
@MainActor
@Test(.ownDefaults) func everyUsedDefineSpacingRowChangesTheLayout() throws {
    func t(_ k: TemplateKind, _ s: Slot...) -> Item { .template(Template(k, s, in: .full)) }
    func eq(_ items: Item...) -> Equation { Equation(root: Slot(items: items)) }
    let x = Slot(text: "x"), two = Slot(text: "2")
    let fraction = eq(t(.fraction, Slot(text: "a"), Slot(text: "b")))
    let sum = eq(t(.bigOperator(.sum, .underOver), x, Slot(text: "i=1"), Slot(text: "n")))
    let root = eq(t(.squareRoot, x))
    let samples: [SpacingDimension: (Double, Equation)] = [
        .lineSpacing: (300, eq(.template(Template(kind: .pile, slots: [Slot(text: "a"), Slot(text: "b")])))),
        .matrixRowSpacing: (300, eq(t(.matrix(rows: 2, columns: 1), Slot(text: "a"), Slot(text: "b")))),
        .matrixColumnSpacing: (300, eq(t(.matrix(rows: 1, columns: 2), Slot(text: "a"), Slot(text: "b")))),
        .superscriptHeight: (90, eq(.char(Char("x")), t(.superscript, two))),
        .subscriptDepth: (60, eq(.char(Char("x")), t(.subscript, two))),
        .subSupGap: (60, eq(.char(Char("x")), t(.subSuperscript, two, two))),
        .limitHeight: (100, sum), .limitDepth: (300, sum),
        .numeratorHeight: (100, fraction), .denominatorDepth: (300, fraction),
        .fractionBarOverhang: (50, fraction), .fractionBarThickness: (30, fraction),
        .subfractionBarThickness: (20, eq(.char(Char("x")), t(.superscript, Slot(items: [t(.fraction, Slot(text: "a"), Slot(text: "b"))])))),
        .fractionGap: (40, fraction),
        .fenceOverhang: (50, eq(t(.parentheses, x))),
        .operatorSpacing: (300, eq(.char(Char("a")), .char(Char("+")), .char(Char("b")), .char(Char("=")), .char(Char("c")))),
        .nonOperatorSpacing: (300, Equation(root: Slot(text: "sinx,y"))),
        .characterWidth: (20, Equation(root: Slot(text: "ab"))),
        .minimumGap: (60, eq(.template(Template(kind: .pile, slots: [Slot(text: "a"), Slot(items: [t(.fraction, Slot(text: "a"), Slot(text: "b"))])])))),
        .radicalGapVertical: (80, root), .radicalGapHorizontal: (40, root),
        .embellishmentGap: (60, eq(.char(Char("x", embellishments: [.dot])))),
        .primeHeight: (90, eq(.char(Char("f", embellishments: [.prime])))),
        .boxStrokeThickness: (30, eq(t(.box(.all), x))),
        .strikeThroughThickness: (30, eq(.char(Char("x", embellishments: [.strikeThrough])))),
        .radicalStrokeThickness: (30, root),
        .horizontalFenceGap: (60, eq(t(.parentheses, x))),
        .matrixLineThickness: (30, eq(.template(Template(kind: .matrix(rows: 1, columns: 2), slots: [x, x], columnLines: [.solid])))),
    ]
    // Every row is wired or marked as not used.
    for dim in SpacingDimension.allCases {
        #expect((samples[dim] != nil) != Spacing.unusedDimensions.contains(dim), "\(dim)")
    }
    func signature(_ r: RowLayout) -> [Double] {
        var out: [Double] = [r.width, r.ascent, r.descent]
        for run in r.runs { out += [run.x, run.y] }
        for rule in r.rules { out += [Double(rule.rect.minX), Double(rule.rect.minY), Double(rule.rect.width), Double(rule.rect.height)] }
        for g in r.glyphs { out += [Double(g.origin.x), Double(g.origin.y)] }
        for st in r.strokes { out += [st.width, Double(st.from.x), Double(st.from.y)] }
        for f in r.slots { out += [Double(f.origin.x), Double(f.origin.y)] }
        return out
    }
    let factory = freshSettings()
    for (dim, (value, equation)) in samples {
        let settings = freshSettings("\(#function).\(dim.rawValue)")
        var spacing = settings.spacing
        spacing[dim] = value
        settings.setSpacing(spacing)
        let before = signature(factory.layout.layout(equation)), after = signature(settings.layout.layout(equation))
        #expect(before != after, "\(dim) = \(value) changes nothing")
    }
    // The issue's case: Fraction bar thickness 5 -> 30 makes the bar 6 times thicker.
    let thick = freshSettings("\(#function).thick")
    var s = thick.spacing
    s[.fractionBarThickness] = 30
    thick.setSpacing(s)
    let bar0 = try #require(factory.layout.layout(fraction).rules.first).rect.height
    let bar1 = try #require(thick.layout.layout(fraction).rules.first).rect.height
    #expect(abs(bar1 / bar0 - 6) < 1e-9)
    // The factory values keep the layout as it was.
    #expect(factory.layoutSpacing == Spacing.standard)
}
