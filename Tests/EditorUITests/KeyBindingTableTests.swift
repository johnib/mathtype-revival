// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
@testable import EditorUI

@Test(.noVisibleWindows) func noDuplicateBindings() {
    var seen = Set<[KeyStroke]>()
    for b in KeyBindingTable.standard.bindings {
        #expect(seen.insert(b.sequence).inserted, "duplicate \(b.sequence)")
    }
}

@Test(.noVisibleWindows) func noCommandBoundTwice() {
    // Only the spaces have a second key (Cmd+K, 0-3, M5 p.103).
    let alternates: Set<[KeyStroke]> = (0...3).map { [KeyBindingTable.symbolPrefix, .digit(Character("\($0)"))] }
        .reduce(into: []) { $0.insert($1) }
    let commands = KeyBindingTable.standard.bindings.filter { !alternates.contains($0.sequence) }.map(\.command)
    #expect(Set(commands).count == commands.count)
}

@Test(.noVisibleWindows) func prefixesAreNotAlsoSingleShortcuts() {
    let table = KeyBindingTable.standard
    #expect(table.prefixes == [KeyBindingTable.templatePrefix, KeyBindingTable.matrixPrefix,
                               KeyBindingTable.greekPrefixStroke, KeyBindingTable.integralPrefix,
                               KeyBindingTable.barPrefix, KeyBindingTable.symbolPrefix,
                               KeyBindingTable.symbolPrefix2, KeyBindingTable.doubleStruckPrefix,
                               .letter("b", .command), .letter("u", .command), .letter("u", [.command, .option]),
                               .code(KeyCodes.f10, .command)])
    let singles = Set(table.bindings.filter { $0.sequence.count == 1 }.map { $0.sequence[0] })
    #expect(singles.isDisjoint(with: table.prefixes))
    #expect(table.bindings.allSatisfy { (1...2).contains($0.sequence.count) })
}

@MainActor
@Test(.noVisibleWindows) func shortcutsDoNotCollideWithMenuKeyEquivalents() {
    var menuStrokes = Set<KeyStroke>()
    // The Style and Size menus show the same shortcuts as the table and run the
    // same commands (StyleSizeMenuTests checks that they agree).
    for top in MainMenu.make().items where top.title != "Style" && top.title != "Size" {
        for item in top.submenu?.items ?? [] where !item.keyEquivalent.isEmpty {
            var m = KeyStroke.Modifiers(item.keyEquivalentModifierMask)
            let key = Character(item.keyEquivalent)
            if key.isUppercase { m.insert(.shift) }
            let lower = Character(key.lowercased())
            if KeyCodes.letters[lower] != nil {
                menuStrokes.insert(.letter(lower, m))
            } else {
                menuStrokes.insert(.char(item.keyEquivalent, m))
            }
        }
    }
    #expect(menuStrokes.contains(.letter("w", .command)))  // the scan works
    let table = KeyBindingTable.standard
    let firstStrokes = Set(table.bindings.map { $0.sequence[0] }).union(table.prefixes)
    #expect(firstStrokes.isDisjoint(with: menuStrokes), "\(firstStrokes.intersection(menuStrokes))")
}

@Test(.noVisibleWindows) func spaceShortcutsAreData() {
    let table = KeyBindingTable.standard
    #expect(table.bindings.contains(KeyBinding([KeyBindingTable.thinSpaceStroke], .thinSpace)))
    #expect(table.bindings.contains(KeyBinding([KeyBindingTable.thickSpaceStroke], .thickSpace)))

    // A changed table changes the handler.
    var custom = table
    custom.bindings.removeAll { $0.command == .thinSpace }
    custom.bindings.append(KeyBinding([.code(KeyCodes.space, [.control, .option])], .thinSpace))
    var m = KeySequenceMatcher(table: custom)
    let ctrlSpace = KeyInput(keyCode: KeyCodes.space, modifiers: .control, characters: " ",
                             charactersIgnoringModifiers: " ")
    #expect(m.feed(ctrlSpace) == .unmatched)
    var optCtrl = ctrlSpace
    optCtrl.modifiers = [.control, .option]
    #expect(m.feed(optCtrl) == .command(.thinSpace))
}

@Test(.noVisibleWindows) func strokeDescriptionsUseMacSymbols() {
    #expect(KeyBindingTable.templatePrefix.description == "⌘T")
    #expect(KeyBindingTable.matrixPrefix.description == "⌃M")
    #expect(KeyBindingTable.thickSpaceStroke.description == "⌃⇧Space")
    #expect(KeyStroke.char("{", [.command, .shift]).description == "⌘{")
}

@Test(.noVisibleWindows) func greekMapHas52DistinctCharacters() {
    #expect(GreekKeyMap.map.count == 52)
    #expect(Set(GreekKeyMap.map.values).count == 52)
    for (latin, greek) in GreekKeyMap.map {
        #expect(GreekKeyMap.reverse[greek] == latin)
    }
    for c in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ" {
        #expect(GreekKeyMap.greek(for: c) != nil, "\(c)")
    }
}

@Test(.noVisibleWindows) func greekMapFollowsMathTypeTable() {
    // MathType 7 shortcut table (Unicode names) for the Symbol-font letters.
    let expected: [Character: UInt32] = [
        "a": 0x03B1, "b": 0x03B2, "g": 0x03B3, "d": 0x03B4, "q": 0x03B8, "w": 0x03C9,
        "c": 0x03C7, "f": 0x03D5, "j": 0x03C6, "v": 0x03D6, "V": 0x03C2, "J": 0x03D1,
        "A": 0x0391, "G": 0x0393, "D": 0x0394, "Q": 0x0398, "W": 0x03A9, "P": 0x03A0, "S": 0x03A3,
    ]
    for (latin, code) in expected {
        #expect(GreekKeyMap.greek(for: latin)?.unicodeScalars.first?.value == code, "\(latin)")
    }
}

/// #6: the K7 template shortcut families, Mac keys (best guess, not verified on 6.7h).
@Test(.noVisibleWindows) func templateShortcutFamiliesMatch() {
    func input(_ code: UInt16, _ m: KeyStroke.Modifiers, _ chars: String) -> KeyInput {
        KeyInput(keyCode: code, modifiers: m, characters: chars, charactersIgnoringModifiers: chars)
    }
    func run(_ inputs: [KeyInput]) -> KeySequenceMatcher.Result {
        var m = KeySequenceMatcher()
        var last = KeySequenceMatcher.Result.unmatched
        for i in inputs { last = m.feed(i) }
        return last
    }
    let cmdShiftI = input(KeyCodes.letters["i"]!, [.command, .shift], "I")
    let cmdCaret = input(KeyCodes.digits["6"]!, [.command, .shift], "^")
    let cmdT = input(KeyCodes.letters["t"]!, .command, "t")
    // Cmd+Shift+I, ! (Shift+1): integral without limits.
    #expect(run([cmdShiftI, input(KeyCodes.digits["1"]!, .shift, "!")])
        == .command(.template(.bigOperator(.integral, .none))))
    // Cmd+Shift+I, Control+2: double integral with a subscript limit.
    #expect(run([cmdShiftI, input(KeyCodes.digits["2"]!, .control, "2")])
        == .command(.template(.bigOperator(.doubleIntegral, .sub))))
    // Cmd+^, - : over-bar; Cmd+^, _ (Shift+-): under-bar; Cmd+^, Control+- : mid strike.
    let minus: UInt16 = 27 // kVK_ANSI_Minus
    #expect(run([cmdCaret, input(minus, [], "-")]) == .command(.template(.bar(.over))))
    #expect(run([cmdCaret, input(minus, .shift, "_")]) == .command(.template(.bar(.under))))
    #expect(run([cmdCaret, input(minus, .control, "-")]) == .command(.template(.bar(.strikeHorizontal))))
    // Cmd+T, Control+Right: right arrow with a lower label; Cmd+T, Control+I: intersection under.
    #expect(run([cmdT, input(KeyCodes.rightArrow, .control, "")])
        == .command(.template(.labeledArrow(.right, .lower))))
    #expect(run([cmdT, input(KeyCodes.letters["i"]!, .control, "i")])
        == .command(.template(.bigOperator(.intersection, .under))))
}
