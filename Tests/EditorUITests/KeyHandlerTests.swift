import AppKit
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
    ("⌘←", [Keys.arrow(KeyCodes.leftArrow, .command)], .nudge(.left)),
    ("⌘→", [Keys.arrow(KeyCodes.rightArrow, .command)], .nudge(.right)),
    ("⌘↑", [Keys.arrow(KeyCodes.upArrow, .command)], .nudge(.up)),
    ("⌘↓", [Keys.arrow(KeyCodes.downArrow, .command)], .nudge(.down)),
    ("⌃Space", [Keys.space(.control)], .thinSpace),
    ("⌃⇧Space", [Keys.space([.control, .shift])], .thickSpace),
]

@MainActor
@Test func everySpecShortcutGivesItsCommand() {
    for (name, events, command) in specShortcuts {
        let results = run(events)
        let expected = Array(repeating: Handling.prefixPending, count: events.count - 1) + [.command(command)]
        #expect(results == expected, "\(name)")
    }
}

@MainActor
@Test func specCoversEveryCommandInTheTable() {
    let specCommands = Set(specShortcuts.map(\.2))
    for binding in KeyBindingTable.standard.bindings {
        #expect(specCommands.contains(binding.command), "\(binding.command) has no spec test")
    }
}

@MainActor
@Test func everyBindingResolvesFromItsOwnStrokes() {
    for binding in KeyBindingTable.standard.bindings {
        let results = run(binding.sequence.map(Keys.event(for:)))
        #expect(results.last == .command(binding.command), "\(binding.sequence)")
    }
}

@MainActor
@Test func nearMissesDoNotMatch() {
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
@Test func shiftedPunctuationMatchesOnTheCharacter() {
    // Real US events carry Shift for these characters; the character decides.
    for (ch, cmd) in [("{", EditorCommand.braces), ("<", .smaller), (">", .larger), ("+", .style(.math))] {
        let e = Keys.punct(ch, .command)
        #expect(e.modifierFlags.contains(.shift), "\(ch) should be typed with Shift")
        #expect(EditorKeyHandler().handle(e) == .command(cmd), "⌘\(ch)")
    }
    #expect(run([Keys.letter("t", .command), Keys.punct("|")]).last == .command(.absoluteValue))
    // A layout where "<" has no Shift (for example a key of its own) still matches.
    let unshifted = Keys.event(code: 50, .command, chars: "<", ignoring: "<")
    #expect(EditorKeyHandler().handle(unshifted) == .command(.smaller))
}

@MainActor
@Test func lettersMatchOnKeyCodeOnAnyLayout() {
    // Hebrew layout: the F key types "כ", Cmd+F must still be a fraction.
    let hebrewF = Keys.event(code: KeyCodes.letters["f"]!, .command, chars: "כ", ignoring: "כ")
    #expect(EditorKeyHandler().handle(hebrewF) == .command(.fraction))
}

@MainActor
@Test func prefixShowsInStatusBarUntilTheSequenceEnds() {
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
@Test func escapeCancelsAPrefix() {
    let h = EditorKeyHandler()
    #expect(run([Keys.letter("t", .command), Keys.escape(), Keys.letter("n")], h)
            == [.prefixPending, .cancelled, .passThrough])
    #expect(h.pendingPrefixDescription == nil)
    #expect(run([Keys.escape()]) == [.passThrough])  // Esc with no prefix is not ours
}

@MainActor
@Test func unknownKeyCancelsAPrefixAndIsConsumed() {
    let h = EditorKeyHandler()
    #expect(run([Keys.letter("t", .command), Keys.letter("z"), Keys.letter("n")], h)
            == [.prefixPending, .cancelled, .passThrough])
    // A shortcut pressed after a prefix cancels; it does not also run.
    #expect(run([Keys.letter("m", .control), Keys.letter("f", .command), Keys.letter("f", .command)], h)
            == [.prefixPending, .cancelled, .command(.fraction)])
    #expect(run([Keys.letter("g", .command), Keys.digit("1")], h) == [.prefixPending, .cancelled])
    #expect(run([Keys.letter("g", .command), Keys.letter("a", .command)], h) == [.prefixPending, .cancelled])
}

@MainActor
@Test func greekOneCharacterForEveryLetter() {
    for (latin, greek) in GreekKeyMap.map {
        let lower = Character(latin.lowercased())
        let second = Keys.letter(lower, latin.isUppercase ? .shift : [])
        #expect(run([Keys.letter("g", .command), second]) == [.prefixPending, .command(.greekCharacter(greek))],
                "⌘G \(latin)")
    }
}

@MainActor
@Test func greekUsesThePhysicalKeyOnNonLatinLayouts() {
    let hebrewA = Keys.event(code: KeyCodes.letters["a"]!, [], chars: "ש", ignoring: "ש")
    #expect(run([Keys.letter("g", .command), hebrewA]).last == .command(.greekCharacter("α")))
    let hebrewShiftQ = Keys.event(code: KeyCodes.letters["q"]!, .shift, chars: "/", ignoring: "/")
    #expect(run([Keys.letter("g", .command), hebrewShiftQ]).last == .command(.greekCharacter("Θ")))
}

@MainActor
@Test func keyUpIsIgnored() {
    let up = Keys.event(code: KeyCodes.letters["f"]!, .command, chars: "f", ignoring: "f", type: .keyUp)
    #expect(EditorKeyHandler().handle(up) == .passThrough)
}
