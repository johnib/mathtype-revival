// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathExport
import Testing
@testable import EditorUI

private typealias Handling = EditorKeyHandler.Handling

@MainActor
private func run(_ events: [NSEvent], _ handler: EditorKeyHandler = EditorKeyHandler()) -> [Handling] {
    events.map { handler.handle($0) }
}

/// The spec table (docs/spec.md, corrected by docs/reference/mathtype6-mac-ui.md
/// section 5), written out by hand so it checks the binding table independently.
@MainActor
private let specShortcuts: [(String, [NSEvent], EditorCommand)] = [
    ("⌘F", [Keys.letter("f", .command)], .fraction),
    ("⌘T ⇧F", [Keys.letter("t", .command), Keys.letter("f", .shift)], .reducedFraction),
    ("⌘/", [Keys.punct("/", .command)], .diagonalFraction),
    ("⌘T ⌃/", [Keys.letter("t", .command), Keys.punct("/", .control)], .slashFraction),
    ("⌘R", [Keys.letter("r", .command)], .squareRoot),
    ("⌘T N", [Keys.letter("t", .command), Keys.letter("n")], .nthRoot),
    ("⌘E", [Keys.letter("e", .command)], .superscript),
    ("⌘L", [Keys.letter("l", .command)], .subscript),
    ("⌘J", [Keys.letter("j", .command)], .subSuperscript),
    ("⌘9", [Keys.digit("9", .command)], .parentheses),
    ("⌘[", [Keys.punct("[", .command)], .brackets),
    ("⌘{", [Keys.punct("{", .command)], .braces),
    ("⌘T |", [Keys.letter("t", .command), Keys.punct("|")], .absoluteValue),
    ("⌘T S", [Keys.letter("t", .command), Keys.letter("s")], .sumWithLimits),
    ("⌘I", [Keys.letter("i", .command)], .integralWithLimits),
    ("⌃M 2", [Keys.letter("m", .control), Keys.digit("2")], .matrix(rows: 2, columns: 2)),
    ("⌃M 3", [Keys.letter("m", .control), Keys.digit("3")], .matrix(rows: 3, columns: 3)),
    ("⌃M 4", [Keys.letter("m", .control), Keys.digit("4")], .matrix(rows: 4, columns: 4)),
    ("⌃M N", [Keys.letter("m", .control), Keys.letter("n")], .matrixDialog),
    // Format > Matrix (Mac menu picture): ^M,A / B / L / R / D / ^D / C.
    ("⌃M A", [Keys.letter("m", .control), Keys.letter("a")], .matrixEdit(.addRowAbove)),
    ("⌃M B", [Keys.letter("m", .control), Keys.letter("b")], .matrixEdit(.addRowBelow)),
    ("⌃M L", [Keys.letter("m", .control), Keys.letter("l")], .matrixEdit(.addColumnLeft)),
    ("⌃M R", [Keys.letter("m", .control), Keys.letter("r")], .matrixEdit(.addColumnRight)),
    ("⌃M D", [Keys.letter("m", .control), Keys.letter("d")], .matrixEdit(.deleteRow)),
    ("⌃M ⌃D", [Keys.letter("m", .control), Keys.letter("d", .control)], .matrixEdit(.deleteColumn)),
    ("⌃M C", [Keys.letter("m", .control), Keys.letter("c")], .changeMatrix),
    // Cmd+T second keys for big operators (reference section 5).
    ("⌘T ⇧S", [Keys.letter("t", .command), Keys.letter("s", .shift)], .template(.bigOperator(.sum, .none))),
    ("⌘T P", [Keys.letter("t", .command), Keys.letter("p")], .template(.bigOperator(.product, .underOver))),
    ("⌘T ⌃S", [Keys.letter("t", .command), Keys.letter("s", .control)], .template(.bigOperator(.sum, .under))),
    ("⌘T ⌃P", [Keys.letter("t", .command), Keys.letter("p", .control)], .template(.bigOperator(.product, .under))),
    ("⌘T ⌃C", [Keys.letter("t", .command), Keys.letter("c", .control)], .template(.bigOperator(.coproduct, .under))),
    ("⌘T ⌃U", [Keys.letter("t", .command), Keys.letter("u", .control)], .template(.bigOperator(.union, .under))),
    ("⌘T ⌃L", [Keys.letter("t", .command), Keys.letter("l", .control)], .template(.limit(.under))),
    // Long division and generic big operator (MathType 7 list, #69).
    ("⌘T D", [Keys.letter("t", .command), Keys.letter("d")], .template(.longDivision)),
    ("⌘T ⇧D", [Keys.letter("t", .command), Keys.letter("d", .shift)], .template(.longDivisionWithQuotient)),
    ("⌘T O", [Keys.letter("t", .command), Keys.letter("o")], .template(.largeOperator(.overUnder))),
    ("⌘T ⇧O", [Keys.letter("t", .command), Keys.letter("o", .shift)], .template(.largeOperator(.over))),
    ("⌘T ⌃O", [Keys.letter("t", .command), Keys.letter("o", .control)], .template(.largeOperator(.under))),
    // The rest of the K7 template shortcuts (#6, best guess, not verified on 6.7h).
    ("⌘T ?", [Keys.letter("t", .command), Keys.punct("?")], .template(.reducedDiagonalFraction)),
    ("⌘T ⇧L", [Keys.letter("t", .command), Keys.letter("l", .shift)], .template(.limit(.over))),
    ("⌘T L", [Keys.letter("t", .command), Keys.letter("l")], .template(.limit(.overUnder))),
    ("⌘T ⇧P", [Keys.letter("t", .command), Keys.letter("p", .shift)], .template(.bigOperator(.product, .none))),
    ("⌘T ⇧C", [Keys.letter("t", .command), Keys.letter("c", .shift)], .template(.bigOperator(.coproduct, .none))),
    ("⌘T C", [Keys.letter("t", .command), Keys.letter("c")], .template(.bigOperator(.coproduct, .underOver))),
    ("⌘T ⇧I", [Keys.letter("t", .command), Keys.letter("i", .shift)], .template(.bigOperator(.intersection, .none))),
    ("⌘T ⌃I", [Keys.letter("t", .command), Keys.letter("i", .control)], .template(.bigOperator(.intersection, .under))),
    ("⌘T I", [Keys.letter("t", .command), Keys.letter("i")], .template(.bigOperator(.intersection, .underOver))),
    ("⌘T ⇧U", [Keys.letter("t", .command), Keys.letter("u", .shift)], .template(.bigOperator(.union, .none))),
    ("⌘T U", [Keys.letter("t", .command), Keys.letter("u")], .template(.bigOperator(.union, .underOver))),
    ("⌘T ⇧→", [Keys.letter("t", .command), Keys.arrow(KeyCodes.rightArrow, .shift)], .template(.labeledArrow(.right, .upper))),
    ("⌘T ⌃→", [Keys.letter("t", .command), Keys.arrow(KeyCodes.rightArrow, .control)], .template(.labeledArrow(.right, .lower))),
    ("⌘T →", [Keys.letter("t", .command), Keys.arrow(KeyCodes.rightArrow)], .template(.labeledArrow(.right, .both))),
    ("⌘T ⇧←", [Keys.letter("t", .command), Keys.arrow(KeyCodes.leftArrow, .shift)], .template(.labeledArrow(.left, .upper))),
    ("⌘T ⌃←", [Keys.letter("t", .command), Keys.arrow(KeyCodes.leftArrow, .control)], .template(.labeledArrow(.left, .lower))),
    ("⌘T ←", [Keys.letter("t", .command), Keys.arrow(KeyCodes.leftArrow)], .template(.labeledArrow(.left, .both))),
    ("⌘T ⇧↑", [Keys.letter("t", .command), Keys.arrow(KeyCodes.upArrow, .shift)], .template(.labeledArrow(.both, .upper))),
    ("⌘T ⌃↑", [Keys.letter("t", .command), Keys.arrow(KeyCodes.upArrow, .control)], .template(.labeledArrow(.both, .lower))),
    ("⌘T ↑", [Keys.letter("t", .command), Keys.arrow(KeyCodes.upArrow)], .template(.labeledArrow(.both, .both))),
    ("⌘⇧I !", [Keys.letter("i", [.command, .shift]), Keys.punct("!")], .template(.bigOperator(.integral, .none))),
    ("⌘⇧I S", [Keys.letter("i", [.command, .shift]), Keys.letter("s")], .template(.bigOperator(.integral, .underOver))),
    ("⌘⇧I ⌃S", [Keys.letter("i", [.command, .shift]), Keys.letter("s", .control)], .template(.bigOperator(.integral, .under))),
    ("⌘⇧I ⌃1", [Keys.letter("i", [.command, .shift]), Keys.digit("1", .control)], .template(.bigOperator(.integral, .sub))),
    ("⌘⇧I @", [Keys.letter("i", [.command, .shift]), Keys.punct("@")], .template(.bigOperator(.doubleIntegral, .none))),
    ("⌘⇧I 2", [Keys.letter("i", [.command, .shift]), Keys.digit("2")], .template(.bigOperator(.doubleIntegral, .under))),
    ("⌘⇧I ⌃2", [Keys.letter("i", [.command, .shift]), Keys.digit("2", .control)], .template(.bigOperator(.doubleIntegral, .sub))),
    ("⌘⇧I #", [Keys.letter("i", [.command, .shift]), Keys.punct("#")], .template(.bigOperator(.tripleIntegral, .none))),
    ("⌘⇧I 3", [Keys.letter("i", [.command, .shift]), Keys.digit("3")], .template(.bigOperator(.tripleIntegral, .under))),
    ("⌘⇧I ⌃3", [Keys.letter("i", [.command, .shift]), Keys.digit("3", .control)], .template(.bigOperator(.tripleIntegral, .sub))),
    ("⌘⇧I ⇧C", [Keys.letter("i", [.command, .shift]), Keys.letter("c", .shift)], .template(.bigOperator(.contourIntegral, .none))),
    ("⌘⇧I C", [Keys.letter("i", [.command, .shift]), Keys.letter("c")], .template(.bigOperator(.contourIntegral, .under))),
    ("⌘⇧I ⌃C", [Keys.letter("i", [.command, .shift]), Keys.letter("c", .control)], .template(.bigOperator(.contourIntegral, .sub))),
    ("⌘⇧I ⇧A", [Keys.letter("i", [.command, .shift]), Keys.letter("a", .shift)], .template(.bigOperator(.areaIntegral, .none))),
    ("⌘⇧I A", [Keys.letter("i", [.command, .shift]), Keys.letter("a")], .template(.bigOperator(.areaIntegral, .under))),
    ("⌘⇧I ⌃A", [Keys.letter("i", [.command, .shift]), Keys.letter("a", .control)], .template(.bigOperator(.areaIntegral, .sub))),
    ("⌘⇧I ⇧V", [Keys.letter("i", [.command, .shift]), Keys.letter("v", .shift)], .template(.bigOperator(.volumeIntegral, .none))),
    ("⌘⇧I V", [Keys.letter("i", [.command, .shift]), Keys.letter("v")], .template(.bigOperator(.volumeIntegral, .under))),
    ("⌘⇧I ⌃V", [Keys.letter("i", [.command, .shift]), Keys.letter("v", .control)], .template(.bigOperator(.volumeIntegral, .sub))),
    ("⌘⇧I ⇧←", [Keys.letter("i", [.command, .shift]), Keys.arrow(KeyCodes.leftArrow, .shift)], .template(.bigOperator(.counterClockwiseIntegral, .none))),
    ("⌘⇧I ←", [Keys.letter("i", [.command, .shift]), Keys.arrow(KeyCodes.leftArrow)], .template(.bigOperator(.counterClockwiseIntegral, .under))),
    ("⌘⇧I ⌃←", [Keys.letter("i", [.command, .shift]), Keys.arrow(KeyCodes.leftArrow, .control)], .template(.bigOperator(.counterClockwiseIntegral, .sub))),
    ("⌘⇧I ⇧→", [Keys.letter("i", [.command, .shift]), Keys.arrow(KeyCodes.rightArrow, .shift)], .template(.bigOperator(.clockwiseIntegral, .none))),
    ("⌘⇧I →", [Keys.letter("i", [.command, .shift]), Keys.arrow(KeyCodes.rightArrow)], .template(.bigOperator(.clockwiseIntegral, .under))),
    ("⌘⇧I ⌃→", [Keys.letter("i", [.command, .shift]), Keys.arrow(KeyCodes.rightArrow, .control)], .template(.bigOperator(.clockwiseIntegral, .sub))),
    ("⌘^ ~", [Keys.punct("^", .command), Keys.punct("~")], .template(.accent(.tilde))),
    ("⌘^ 6", [Keys.punct("^", .command), Keys.digit("6")], .template(.accent(.hat))),
    ("⌘^ 9", [Keys.punct("^", .command), Keys.digit("9")], .template(.accent(.arc))),
    ("⌘^ J", [Keys.punct("^", .command), Keys.letter("j")], .template(.box([.top, .right]))),
    ("⌘^ -", [Keys.punct("^", .command), Keys.punct("-")], .template(.bar(.over))),
    ("⌘^ D", [Keys.punct("^", .command), Keys.letter("d")], .template(.bar(.overDouble))),
    ("⌘^ _", [Keys.punct("^", .command), Keys.punct("_")], .template(.bar(.under))),
    ("⌘^ ⇧D", [Keys.punct("^", .command), Keys.letter("d", .shift)], .template(.bar(.underDouble))),
    ("⌘^ →", [Keys.punct("^", .command), Keys.arrow(KeyCodes.rightArrow)], .template(.accent(.overRightArrow))),
    ("⌘^ ←", [Keys.punct("^", .command), Keys.arrow(KeyCodes.leftArrow)], .template(.accent(.overLeftArrow))),
    ("⌘^ ⌃→", [Keys.punct("^", .command), Keys.arrow(KeyCodes.rightArrow, .control)], .template(.accent(.overRightHarpoon))),
    ("⌘^ ↑", [Keys.punct("^", .command), Keys.arrow(KeyCodes.upArrow)], .template(.accent(.overDoubleArrow))),
    ("⌘^ ⇧→", [Keys.punct("^", .command), Keys.arrow(KeyCodes.rightArrow, .shift)], .template(.accent(.underRightArrow))),
    ("⌘^ ⇧←", [Keys.punct("^", .command), Keys.arrow(KeyCodes.leftArrow, .shift)], .template(.accent(.underLeftArrow))),
    ("⌘^ ⌃⇧→", [Keys.punct("^", .command), Keys.arrow(KeyCodes.rightArrow, [.control, .shift])], .template(.accent(.underRightHarpoon))),
    ("⌘^ ⇧↑", [Keys.punct("^", .command), Keys.arrow(KeyCodes.upArrow, .shift)], .template(.accent(.underDoubleArrow))),
    ("⌘^ ⌃-", [Keys.punct("^", .command), Keys.punct("-", .control)], .template(.bar(.strikeHorizontal))),
    ("⌘^ X", [Keys.punct("^", .command), Keys.letter("x")], .template(.bar(.strikeX))),
    ("⌘^ /", [Keys.punct("^", .command), Keys.punct("/")], .template(.bar(.strikeUp))),
    ("⌘^ \\", [Keys.punct("^", .command), Keys.punct("\\")], .template(.bar(.strikeDown))),
    ("⌘⇧=", [Keys.punct("+", .command)], .style(.math)),
    ("⌘⇧E", [Keys.letter("e", [.command, .shift])], .style(.text)),
    ("⌘⇧F", [Keys.letter("f", [.command, .shift])], .style(.function)),
    ("⌘⇧V", [Keys.letter("v", [.command, .shift])], .style(.variable)),
    ("⌘⇧G", [Keys.letter("g", [.command, .shift])], .style(.greek)),
    ("⌘⇧B", [Keys.letter("b", [.command, .shift])], .style(.vectorMatrix)),
    ("⇧⌘U", [Keys.letter("u", [.command, .shift])], .style(.user1)),
    ("⌥⇧⌘U", [Keys.letter("u", [.command, .shift, .option])], .style(.user2)),
    ("⌘G A", [Keys.letter("g", .command), Keys.letter("a")], .greekCharacter("α")),
    ("⌘<", [Keys.punct("<", .command)], .smaller),
    ("⌘>", [Keys.punct(">", .command)], .larger),
    ("Tab", [Keys.tab()], .nextSlot),
    ("⇧Tab", [Keys.tab(.shift)], .previousSlot),
    ("⇧⌘S", [Keys.letter("s", [.command, .shift])], .selectSlot),
    ("⇧⌘←", [Keys.arrow(KeyCodes.leftArrow, [.command, .shift])], .skipLeft),
    ("⇧⌘→", [Keys.arrow(KeyCodes.rightArrow, [.command, .shift])], .skipRight),
    ("⌘←", [Keys.arrow(KeyCodes.leftArrow, .command)], .nudge(.left)),
    ("⌘→", [Keys.arrow(KeyCodes.rightArrow, .command)], .nudge(.right)),
    ("⌘↑", [Keys.arrow(KeyCodes.upArrow, .command)], .nudge(.up)),
    ("⌘↓", [Keys.arrow(KeyCodes.downArrow, .command)], .nudge(.down)),
    ("⌃Space", [Keys.space(.control)], .thinSpace),
    ("⌃⇧Space", [Keys.space([.control, .shift])], .thickSpace),
    // The other spaces (M5 p.103, #90).
    ("⇧Space", [Keys.space(.shift)], .zeroSpace),
    ("⌃⌥Space", [Keys.space([.control, .option])], .onePointSpace),
    ("⌘K 0", [Keys.letter("k", .command), Keys.digit("0")], .zeroSpace),
    ("⌘K 1", [Keys.letter("k", .command), Keys.digit("1")], .onePointSpace),
    ("⌘K 2", [Keys.letter("k", .command), Keys.digit("2")], .thinSpace),
    ("⌘K 3", [Keys.letter("k", .command), Keys.digit("3")], .thickSpace),
    ("⌘K 4", [Keys.letter("k", .command), Keys.digit("4")], .emSpace),
    // Fence alignment (K7 Ctrl+Shift+A, #219).
    ("⌘⇧A", [Keys.letter("a", [.command, .shift])], .rotateFenceAlignment),
    // Toolbar focus (M5 p.35, TB7, #354).
    ("⌘F5", [Keys.function(KeyCodes.f5, .command)], .focusToolbar(.symbolPalettes)),
    ("⌘F6", [Keys.function(KeyCodes.f6, .command)], .focusToolbar(.templatePalettes)),
    ("⌘F7", [Keys.function(KeyCodes.f7, .command)], .focusToolbar(.smallBar)),
    ("⌘F8", [Keys.function(KeyCodes.f8, .command)], .focusToolbar(.largeTabbedBar)),
    ("⌘F9", [Keys.function(KeyCodes.f9, .command)], .focusToolbar(.smallTabbedBar)),
] + (1...9).map { n in
    ("⌘F10 \(n)", [Keys.function(KeyCodes.f10, .command), Keys.digit(Character("\(n)"))], .bringTabToFront(n - 1))
}

@MainActor
@Test(.noVisibleWindows) func everySpecShortcutGivesItsCommand() {
    for (name, events, command) in specShortcuts {
        let results = run(events)
        let expected = Array(repeating: Handling.prefixPending, count: events.count - 1) + [.command(command)]
        #expect(results == expected, "\(name)")
    }
}

@MainActor
@Test(.noVisibleWindows) func specCoversEveryCommandInTheTable() {
    let specCommands = Set(specShortcuts.map(\.2))
    // Symbols have their own hand-written tables (SymbolShortcutTests).
    for binding in KeyBindingTable.standard.bindings {
        if case .symbol = binding.command { continue }
        #expect(specCommands.contains(binding.command), "\(binding.command) has no spec test")
    }
}

@MainActor
@Test(.noVisibleWindows) func everyBindingResolvesFromItsOwnStrokes() {
    for binding in KeyBindingTable.standard.bindings {
        let results = run(binding.sequence.map(Keys.event(for:)))
        #expect(results.last == .command(binding.command), "\(binding.sequence)")
    }
}

@MainActor
@Test(.noVisibleWindows) func nearMissesDoNotMatch() {
    // Shift matters for letters; missing Shift or Control after Cmd+T is not the shortcut.
    #expect(run([Keys.punct(",", .command)]) == [.passThrough])          // ⌘, is not ⌘<
    #expect(run([Keys.punct(".", .command)]) == [.passThrough])          // ⌘. is not ⌘>
    #expect(run([Keys.punct("=", .command)]) == [.passThrough])          // ⌘= is not ⌘⇧=
    #expect(run([Keys.punct("\\", .command)]) == [.passThrough])
    #expect(run([Keys.space(.command)]) == [.passThrough])               // Spotlight, not thin space
    #expect(run([Keys.space([.command, .shift])]) == [.passThrough])
    #expect(run([Keys.letter("m", .command)]) == [.passThrough])         // Window > Minimize
    #expect(run([Keys.letter("f")]) == [.passThrough])
    #expect(run([Keys.arrow(KeyCodes.leftArrow)]) == [.passThrough])
    #expect(run([Keys.letter("t", .command), Keys.letter("f")]) == [.prefixPending, .cancelled])
    #expect(run([Keys.letter("t", .command), Keys.punct("/")]) == [.prefixPending, .cancelled])
    #expect(run([Keys.letter("t", .command), Keys.punct("\\")]) == [.prefixPending, .cancelled])
    #expect(run([Keys.letter("m", .command), Keys.digit("2")]) == [.passThrough, .passThrough])
}

@MainActor
@Test(.noVisibleWindows) func shiftedPunctuationMatchesOnTheCharacter() {
    // Real US events carry Shift for these characters; the character decides.
    for (ch, cmd) in [("{", EditorCommand.braces), ("<", .smaller), (">", .larger), ("+", .style(.math))] {
        let e = Keys.punct(ch, .command)
        #expect(e.modifierFlags.contains(.shift), "\(ch) should be typed with Shift")
        #expect(EditorKeyHandler().handle(e) == .command(cmd), "⌘\(ch)")
    }
    #expect(run([Keys.letter("t", .command), Keys.punct("|")]).last == .command(.absoluteValue))
    // A layout where "<" has a key of its own is in KeyLayoutTests.
}

@MainActor
@Test(.noVisibleWindows) func lettersMatchOnKeyCodeOnAnyLayout() {
    // Hebrew layout: the F key types "כ", Cmd+F must still be a fraction.
    let hebrewF = Keys.event(code: KeyCodes.letters["f"]!, .command, chars: "כ", ignoring: "כ")
    #expect(EditorKeyHandler().handle(hebrewF) == .command(.fraction))
}

@MainActor
@Test(.noVisibleWindows) func prefixShowsInStatusBarUntilTheSequenceEnds() {
    let h = EditorKeyHandler()
    #expect(h.pendingPrefixDescription == nil)
    #expect(h.handle(Keys.letter("t", .command)) == .prefixPending)
    #expect(h.pendingPrefixDescription == "⌘T…")
    #expect(h.handle(Keys.letter("n")) == .command(.nthRoot))
    #expect(h.pendingPrefixDescription == nil)

    _ = h.handle(Keys.letter("m", .control))
    #expect(h.pendingPrefixDescription == "⌃M…")
    _ = h.handle(Keys.digit("3"))
    #expect(h.pendingPrefixDescription == nil)

    _ = h.handle(Keys.letter("g", .command))
    #expect(h.pendingPrefixDescription == "⌘G…")
}

@MainActor
@Test(.noVisibleWindows) func escapeCancelsAPrefix() {
    let h = EditorKeyHandler()
    #expect(run([Keys.letter("t", .command), Keys.escape(), Keys.letter("n")], h)
            == [.prefixPending, .cancelled, .passThrough])
    #expect(h.pendingPrefixDescription == nil)
    #expect(run([Keys.escape()]) == [.passThrough])  // Esc with no prefix is not ours
}

@MainActor
@Test(.noVisibleWindows) func unknownKeyCancelsAPrefixAndIsConsumed() {
    let h = EditorKeyHandler()
    #expect(run([Keys.letter("t", .command), Keys.letter("z"), Keys.letter("n")], h)
            == [.prefixPending, .cancelled, .passThrough])
    // A shortcut pressed after a prefix cancels; it does not also run.
    #expect(run([Keys.letter("m", .control), Keys.letter("f", .command), Keys.letter("f", .command)], h)
            == [.prefixPending, .cancelled, .command(.fraction)])
    #expect(run([Keys.letter("g", .command), Keys.digit("1")], h) == [.prefixPending, .cancelled])
    #expect(run([Keys.letter("g", .command), Keys.letter("e", .command)], h) == [.prefixPending, .cancelled])
    // A command of the menu is for the menu, also after a prefix (#501).
    #expect(run([Keys.letter("g", .command), Keys.letter("a", .command), Keys.letter("n")], h)
            == [.prefixPending, .passThrough, .passThrough])
}

@MainActor
@Test(.noVisibleWindows) func greekOneCharacterForEveryLetter() {
    for (latin, greek) in GreekKeyMap.map {
        let lower = Character(latin.lowercased())
        let second = Keys.letter(lower, latin.isUppercase ? .shift : [])
        #expect(run([Keys.letter("g", .command), second]) == [.prefixPending, .command(.greekCharacter(greek))],
                "⌘G \(latin)")
    }
}

@MainActor
@Test(.noVisibleWindows) func greekUsesThePhysicalKeyOnNonLatinLayouts() {
    let hebrewA = Keys.event(code: KeyCodes.letters["a"]!, [], chars: "ש", ignoring: "ש")
    #expect(run([Keys.letter("g", .command), hebrewA]).last == .command(.greekCharacter("α")))
    let hebrewShiftQ = Keys.event(code: KeyCodes.letters["q"]!, .shift, chars: "/", ignoring: "/")
    #expect(run([Keys.letter("g", .command), hebrewShiftQ]).last == .command(.greekCharacter("Θ")))
}

@MainActor
@Test(.noVisibleWindows) func keyUpIsIgnored() {
    let up = Keys.event(code: KeyCodes.letters["f"]!, .command, chars: "f", ignoring: "f", type: .keyUp)
    #expect(EditorKeyHandler().handle(up) == .passThrough)
}

/// #575: Cmd+T, a click in the equation, n: the click ends the shortcut and puts the insertion point there.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aClickEndsTheFirstKeyOfAShortcut() {
    let e = EditorDriver()
    e.type("abc"); e.cmd("t")
    #expect(e.controller.statusText.contains("⌘T…"))
    e.click(e.point(EditorDriver.at(1)))
    #expect(!e.controller.statusText.contains("⌘T…") && e.state.cursor == EditorDriver.at(1))
    e.type("n")
    #expect(e.text == "anbc")
    // One character in another style (Cmd+B), and a click with Shift, which selects.
    e.cmd("b")
    e.click(e.point(EditorDriver.at(4)), .shift)
    #expect(e.state.selection == 2..<4)
    e.type("d")
    #expect(e.text == "and" && e.state.equation.root.items.last?.char?.style == nil)
    // A shortcut after the click works.
    e.cmd("t"); e.click(e.point(EditorDriver.at(3))); e.cmd("t"); e.type("n")
    #expect(e.state.equation.root.items.last?.template?.kind == .nthRoot)
}

/// #588: Cmd+T, a pick from the toolbar or a menu with the mouse, n: the pick ends the shortcut.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aPickFromTheToolbarEndsTheFirstKeyOfAShortcut() throws {
    let e = EditorDriver()
    let toolbar = try #require(e.controller.paletteToolbar)
    let alpha = try #require(PaletteCatalog.greekLower.items.first)
    let picks: [@MainActor () throws -> Void] = [
        { toolbar.onPick?(alpha) }, // a symbol
        { toolbar.onPick?(PaletteCatalog.templatePalettes[0].items[0]) }, // a template
        { try #require(toolbar.tabCells.first).pick() }, // an expression of the tabbed bar
        { try e.choose("Larger") }, // a menu
    ]
    for (n, pick) in picks.enumerated() {
        e.view.load(Equation())
        e.cmd("t")
        #expect(e.controller.statusText.contains("⌘T…"))
        try pick()
        #expect(!e.controller.statusText.contains("⌘T…"), "pick \(n)")
        let before = e.text
        e.type("n")
        #expect(e.text != before && !e.text.contains("root"), "pick \(n): \(e.text)")
    }
    // A shortcut of two keys still works, also one that goes through the same command.
    e.view.load(Equation())
    e.cmd("t"); e.type("n")
    #expect(e.state.equation.root.items.first?.template?.kind == .nthRoot)
}

/// #590: the same for the Edit menu with the mouse: Undo, Redo, Cut and Paste.
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: ["Undo", "Redo", "Cut", "Paste"])
func anEditMenuItemEndsTheFirstKeyOfAShortcut(_ title: String) throws {
    let e = EditorDriver()
    e.type("ab")
    if title == "Redo" { e.view.undo(nil) }
    if title == "Cut" { e.cmd("a") }
    if title == "Paste" {
        // A copied equation into an empty editor: it becomes the whole equation.
        e.view.load(Equation())
        e.pasteboard.clearContents()
        e.pasteboard.setData(try PDFWriter.make(Equation(root: Slot(text: "ab"))).data, forType: .pdf)
    }
    e.cmd("t")
    #expect(e.controller.statusText.contains("⌘T…"))
    try e.choose(title)
    #expect(!e.controller.statusText.contains("⌘T…"))
    #expect(e.text == (title == "Undo" || title == "Cut" ? "" : "ab"), "the command itself works: \(e.text)")
    e.type("n")
    #expect(e.text.hasSuffix("n") && !e.text.contains("root"), "\(e.text)")
}
