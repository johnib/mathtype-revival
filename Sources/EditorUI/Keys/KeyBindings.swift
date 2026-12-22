// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// The editor's keyboard shortcuts, as data. Change shortcuts here only.
///
/// Sources: docs/spec.md (shortcut table) and
/// docs/reference/mathtype6-mac-ui.md section 5 (Mac exceptions to "Cmd for Ctrl").
/// From the reference: spaces use Control, not Cmd; matrices use Control+M;
/// in Cmd+T sequences Control replaces the Windows Alt; nudge is Cmd+arrows.
public struct KeyBinding: Hashable, Sendable {
    public let sequence: [KeyStroke]
    public let command: EditorCommand

    public init(_ sequence: [KeyStroke], _ command: EditorCommand) {
        self.sequence = sequence
        self.command = command
    }
}

public struct KeyBindingTable: Sendable {
    /// One- and two-stroke shortcuts. The first stroke of a two-stroke
    /// shortcut is a prefix (Cmd+T, Control+M).
    public var bindings: [KeyBinding]
    /// Prefix for one Greek character: the next letter becomes Greek (see GreekKeyMap).
    public var greekPrefix: KeyStroke
    /// One-shot styles: the next typed character gets the style, then typing goes on as before.
    public var oneShots: [KeyStroke: Style]

    public init(bindings: [KeyBinding], greekPrefix: KeyStroke, oneShots: [KeyStroke: Style] = [:]) {
        self.bindings = bindings
        self.greekPrefix = greekPrefix
        self.oneShots = oneShots
    }

    /// All prefix strokes: first strokes of two-stroke bindings, the Greek prefix and the one-shots.
    public var prefixes: Set<KeyStroke> {
        Set(bindings.filter { $0.sequence.count > 1 }.map { $0.sequence[0] }).union([greekPrefix])
            .union(oneShots.keys)
    }
}

public extension KeyBindingTable {
    // Prefix strokes.
    static let templatePrefix = KeyStroke.letter("t", .command)     // ⌘T
    static let matrixPrefix = KeyStroke.letter("m", .control)       // ⌃M (Control on Mac too, verified)
    static let greekPrefixStroke = KeyStroke.letter("g", .command)  // ⌘G
    static let integralPrefix = KeyStroke.letter("i", [.command, .shift]) // ⌘⇧I (K7 Ctrl+Shift+I)
    static let barPrefix = KeyStroke.char("^", .command)               // ⌘^ = ⌘⇧6 (K7 Ctrl+^)

    // Spaces. macOS conflict: Control+Space is the system shortcut "Select the
    // previous input source" (System Settings > Keyboard > Keyboard Shortcuts >
    // Input Sources), and the system takes it before the app when it is on.
    // The old spec value Cmd+Space is Spotlight. Kept as data so a preference
    // can change them.
    static let thinSpaceStroke = KeyStroke.code(KeyCodes.space, .control)            // ⌃Space
    static let thickSpaceStroke = KeyStroke.code(KeyCodes.space, [.control, .shift]) // ⌃⇧Space
    static let zeroSpaceStroke = KeyStroke.code(KeyCodes.space, .shift)                  // ⇧Space
    static let onePointSpaceStroke = KeyStroke.code(KeyCodes.space, [.control, .option]) // ⌃⌥Space
    /// Cmd+K, then a key: symbols and the spaces 0-4 (M5 p.103, K7).
    static let symbolPrefix = KeyStroke.letter("k", .command)                            // ⌘K
    /// Cmd+Shift+K, then a key: operators, logic, angles (K7).
    static let symbolPrefix2 = KeyStroke.letter("k", [.command, .shift])                 // ⌘⇧K
    /// Cmd+D, then a capital: blackboard bold ℝ ℤ ℂ ℚ ℕ (K7).
    static let doubleStruckPrefix = KeyStroke.letter("d", .command)                      // ⌘D

    /// A symbol with its palette item's style (PaletteCatalog; a test checks they agree).
    private static func sym(_ prefix: KeyStroke, _ key: KeyStroke, _ s: Unicode.Scalar, _ style: Style? = nil) -> KeyBinding {
        KeyBinding([prefix, key], .symbol(s, style: style))
    }

    /// The MathType 7 symbol shortcuts (K7, docs.wiris.com "MathType 7 keyboard shortcuts"):
    /// Windows Ctrl -> Cmd, Alt -> Option. Inferred for 6.7h.
    static let symbolBindings: [KeyBinding] = {
        let k = symbolPrefix, K = symbolPrefix2, d = doubleStruckPrefix
        let left = KeyCodes.leftArrow, right = KeyCodes.rightArrow, up = KeyCodes.upArrow, down = KeyCodes.downArrow
        return [
            // Relations
            sym(k, .char(","), "\u{2264}"), sym(k, .char("."), "\u{2265}"), sym(k, .char("~", .option), "\u{223C}"),
            sym(k, .char("~"), "\u{2248}"), sym(k, .char("+"), "\u{2260}"), sym(k, .char("="), "\u{2261}"),
            sym(k, .letter("p"), "\u{221D}"),
            // Operators and sets
            sym(k, .letter("t"), "\u{00D7}"),
            sym(k, .letter("e"), "\u{2208}"), sym(k, .letter("e", .shift), "\u{2209}"),
            sym(k, .letter("u"), "\u{222A}"), sym(k, .letter("x"), "\u{2229}"),
            sym(k, .letter("u", .shift), "\u{222A}", .extraMath), sym(k, .letter("x", .shift), "\u{2229}", .extraMath),
            sym(k, .letter("c"), "\u{2282}"), sym(k, .letter("s"), "\u{2283}"), sym(k, .letter("c", .shift), "\u{2284}"),
            sym(k, .letter("o"), "\u{2205}"),
            // Miscellaneous
            sym(k, .letter("d"), "\u{2202}", .symbol), sym(k, .letter("a"), "\u{2135}", .symbol),
            sym(k, .letter("i", .shift), "\u{2111}", .symbol), sym(k, .letter("r", .shift), "\u{211C}", .symbol),
            sym(k, .letter("i"), "\u{221E}", .symbol), sym(k, .letter("h"), "\u{210F}", .extraMath),
            sym(k, .letter("l"), "\u{019B}", .extraMath),
            // Arrows: Shift = double, Option = both ways.
            sym(k, .code(left, .option), "\u{2194}"), sym(k, .code(right), "\u{2192}"), sym(k, .code(left), "\u{2190}"),
            sym(k, .code(up, .option), "\u{2195}"), sym(k, .code(up), "\u{2191}"), sym(k, .code(down), "\u{2193}"),
            sym(k, .code(left, [.option, .shift]), "\u{21D4}"), sym(k, .code(right, .shift), "\u{21D2}"),
            sym(k, .code(left, .shift), "\u{21D0}"), sym(k, .code(up, [.option, .shift]), "\u{21D5}"),
            sym(k, .code(up, .shift), "\u{21D1}"), sym(k, .code(down, .shift), "\u{21D3}"),
            sym(k, .code(KeyCodes.tab), "\u{21A6}"), sym(k, .code(KeyCodes.returnKey), "\u{21B5}"),

            // Cmd+Shift+K: operators, brackets, logic, angles
            sym(K, .char("="), "\u{00B1}"), sym(K, .char("+"), "\u{2213}"), sym(K, .char("*"), "\u{2217}"),
            sym(K, .char("/"), "\u{00F7}"), sym(K, .char("."), "\u{22C5}"), sym(K, .digit("8"), "\u{2022}"),
            sym(K, .char("<"), "\u{27E8}"), sym(K, .char(">"), "\u{27E9}"), sym(K, .char("["), "\u{27E6}"),
            sym(K, .char("]"), "\u{27E7}"),
            sym(K, .letter("t"), "\u{2234}"), sym(K, .letter("b"), "\u{2235}"), sym(K, .letter("e"), "\u{2203}"),
            sym(K, .letter("a"), "\u{2200}"), sym(K, .letter("n"), "\u{00AC}"), sym(K, .digit("7"), "\u{2227}"),
            sym(K, .char("\\"), "\u{2228}"),
            sym(K, .letter("o"), "\u{03A9}", .symbol), sym(K, .letter("o", .shift), "\u{2127}", .extraMath),
            sym(K, .letter("l"), "\u{2113}", .extraMath), sym(K, .letter("d"), "\u{00B0}", .symbol),
            sym(K, .letter("a", .shift), "\u{2220}", .symbol), sym(K, .letter("a", .option), "\u{2221}", .extraMath),
            sym(K, .letter("a", [.option, .shift]), "\u{2222}", .extraMath),
            sym(K, .letter("p"), "\u{22A5}", .symbol), sym(K, .char("|"), "\u{2225}", .extraMath),

            // Cmd+D: blackboard bold (Extra Math, like the Miscellaneous palette)
            sym(d, .letter("r", .shift), "\u{211D}", .extraMath), sym(d, .letter("z", .shift), "\u{2124}", .extraMath),
            sym(d, .letter("c", .shift), "\u{2102}", .extraMath), sym(d, .letter("q", .shift), "\u{211A}", .extraMath),
            sym(d, .letter("n", .shift), "\u{2115}", .extraMath),
        ]
    }()

    static let standard = KeyBindingTable(
        bindings: [
            // Fractions and radicals
            KeyBinding([.letter("f", .command)], .fraction),
            KeyBinding([templatePrefix, .letter("f", .shift)], .reducedFraction),
            KeyBinding([.char("/", .command)], .diagonalFraction),
            KeyBinding([templatePrefix, .char("/", .control)], .slashFraction),
            KeyBinding([.letter("r", .command)], .squareRoot),
            KeyBinding([templatePrefix, .letter("n")], .nthRoot),
            // Long division: Cmd+T, D / Shift+D (MathType 7 shortcut list, Inferred).
            KeyBinding([templatePrefix, .letter("d")], .template(.longDivision)),
            KeyBinding([templatePrefix, .letter("d", .shift)], .template(.longDivisionWithQuotient)),

            // Scripts
            KeyBinding([.letter("e", .command)], .superscript),
            KeyBinding([.letter("l", .command)], .subscript),
            KeyBinding([.letter("j", .command)], .subSuperscript),

            // Fences. Cmd+9 is the 9 key (layout independent); [ and { are characters.
            KeyBinding([.digit("9", .command)], .parentheses),
            KeyBinding([.char("[", .command)], .brackets),
            KeyBinding([.char("{", .command)], .braces),
            KeyBinding([templatePrefix, .char("|")], .absoluteValue),

            // Big operators
            KeyBinding([templatePrefix, .letter("s")], .sumWithLimits),
            KeyBinding([.letter("i", .command)], .integralWithLimits),
            // Cmd+T second keys (docs/reference/mathtype6-mac-ui.md section 5, Inferred):
            // Shift+S sum without limits, P product; Control replaces the Windows Alt
            // for the lower-limit-only forms.
            KeyBinding([templatePrefix, .letter("s", .shift)], .template(.bigOperator(.sum, .none))),
            KeyBinding([templatePrefix, .letter("p")], .template(.bigOperator(.product, .underOver))),
            KeyBinding([templatePrefix, .letter("s", .control)], .template(.bigOperator(.sum, .under))),
            KeyBinding([templatePrefix, .letter("p", .control)], .template(.bigOperator(.product, .under))),
            KeyBinding([templatePrefix, .letter("c", .control)], .template(.bigOperator(.coproduct, .under))),
            KeyBinding([templatePrefix, .letter("u", .control)], .template(.bigOperator(.union, .under))),
            KeyBinding([templatePrefix, .letter("l", .control)], .template(.limit(.under))),
            // Generic big operator with limits over / under: Cmd+T, O (both), Shift+O (over),
            // Control+O (under) (MathType 7 shortcut list, Inferred).
            KeyBinding([templatePrefix, .letter("o")], .template(.largeOperator(.overUnder))),
            KeyBinding([templatePrefix, .letter("o", .shift)], .template(.largeOperator(.over))),
            KeyBinding([templatePrefix, .letter("o", .control)], .template(.largeOperator(.under))),

            // The rest of the MathType 7 template shortcuts (K7). Best guess, not verified on
            // 6.7h: Windows Ctrl -> Cmd; a Windows Alt second key -> Control, as K7 notes for
            // Cmd+T, Alt+/ / L / O / S / P / C / U, applied to the rows K7 leaves without a Mac
            // column (Cmd+T, Alt+I and arrows; Cmd+Shift+I, Alt+...; Cmd+^, Alt+...).
            KeyBinding([templatePrefix, .char("?")], .template(.reducedDiagonalFraction)),
            KeyBinding([templatePrefix, .letter("l", .shift)], .template(.limit(.over))),
            KeyBinding([templatePrefix, .letter("l")], .template(.limit(.overUnder))),
            KeyBinding([templatePrefix, .letter("p", .shift)], .template(.bigOperator(.product, .none))),
            KeyBinding([templatePrefix, .letter("c", .shift)], .template(.bigOperator(.coproduct, .none))),
            KeyBinding([templatePrefix, .letter("c")], .template(.bigOperator(.coproduct, .underOver))),
            KeyBinding([templatePrefix, .letter("i", .shift)], .template(.bigOperator(.intersection, .none))),
            KeyBinding([templatePrefix, .letter("i", .control)], .template(.bigOperator(.intersection, .under))),
            KeyBinding([templatePrefix, .letter("i")], .template(.bigOperator(.intersection, .underOver))),
            KeyBinding([templatePrefix, .letter("u", .shift)], .template(.bigOperator(.union, .none))),
            KeyBinding([templatePrefix, .letter("u")], .template(.bigOperator(.union, .underOver))),
            // Labeled arrows: Shift = upper label, Control = lower label, plain = both.
            // macOS conflict: Control+Left/Right is "Move a space" in Mission Control when on.
            KeyBinding([templatePrefix, .code(KeyCodes.rightArrow, .shift)], .template(.labeledArrow(.right, .upper))),
            KeyBinding([templatePrefix, .code(KeyCodes.rightArrow, .control)], .template(.labeledArrow(.right, .lower))),
            KeyBinding([templatePrefix, .code(KeyCodes.rightArrow)], .template(.labeledArrow(.right, .both))),
            KeyBinding([templatePrefix, .code(KeyCodes.leftArrow, .shift)], .template(.labeledArrow(.left, .upper))),
            KeyBinding([templatePrefix, .code(KeyCodes.leftArrow, .control)], .template(.labeledArrow(.left, .lower))),
            KeyBinding([templatePrefix, .code(KeyCodes.leftArrow)], .template(.labeledArrow(.left, .both))),
            KeyBinding([templatePrefix, .code(KeyCodes.upArrow, .shift)], .template(.labeledArrow(.both, .upper))),
            KeyBinding([templatePrefix, .code(KeyCodes.upArrow, .control)], .template(.labeledArrow(.both, .lower))),
            KeyBinding([templatePrefix, .code(KeyCodes.upArrow)], .template(.labeledArrow(.both, .both))),

            // Integrals: Cmd+Shift+I, then a key (K7 "Ctrl+Shift+I"). Shift / symbol = no
            // limits, plain = under limit, Control = subscript limit.
            KeyBinding([integralPrefix, .char("!")], .template(.bigOperator(.integral, .none))),
            KeyBinding([integralPrefix, .letter("s")], .template(.bigOperator(.integral, .underOver))),
            KeyBinding([integralPrefix, .letter("s", .control)], .template(.bigOperator(.integral, .under))),
            KeyBinding([integralPrefix, .digit("1", .control)], .template(.bigOperator(.integral, .sub))),
            KeyBinding([integralPrefix, .char("@")], .template(.bigOperator(.doubleIntegral, .none))),
            KeyBinding([integralPrefix, .digit("2")], .template(.bigOperator(.doubleIntegral, .under))),
            KeyBinding([integralPrefix, .digit("2", .control)], .template(.bigOperator(.doubleIntegral, .sub))),
            KeyBinding([integralPrefix, .char("#")], .template(.bigOperator(.tripleIntegral, .none))),
            KeyBinding([integralPrefix, .digit("3")], .template(.bigOperator(.tripleIntegral, .under))),
            KeyBinding([integralPrefix, .digit("3", .control)], .template(.bigOperator(.tripleIntegral, .sub))),
            KeyBinding([integralPrefix, .letter("c", .shift)], .template(.bigOperator(.contourIntegral, .none))),
            KeyBinding([integralPrefix, .letter("c")], .template(.bigOperator(.contourIntegral, .under))),
            KeyBinding([integralPrefix, .letter("c", .control)], .template(.bigOperator(.contourIntegral, .sub))),
            KeyBinding([integralPrefix, .letter("a", .shift)], .template(.bigOperator(.areaIntegral, .none))),
            KeyBinding([integralPrefix, .letter("a")], .template(.bigOperator(.areaIntegral, .under))),
            KeyBinding([integralPrefix, .letter("a", .control)], .template(.bigOperator(.areaIntegral, .sub))),
            KeyBinding([integralPrefix, .letter("v", .shift)], .template(.bigOperator(.volumeIntegral, .none))),
            KeyBinding([integralPrefix, .letter("v")], .template(.bigOperator(.volumeIntegral, .under))),
            KeyBinding([integralPrefix, .letter("v", .control)], .template(.bigOperator(.volumeIntegral, .sub))),
            KeyBinding([integralPrefix, .code(KeyCodes.leftArrow, .shift)],
                       .template(.bigOperator(.counterClockwiseIntegral, .none))),
            KeyBinding([integralPrefix, .code(KeyCodes.leftArrow)], .template(.bigOperator(.counterClockwiseIntegral, .under))),
            KeyBinding([integralPrefix, .code(KeyCodes.leftArrow, .control)],
                       .template(.bigOperator(.counterClockwiseIntegral, .sub))),
            KeyBinding([integralPrefix, .code(KeyCodes.rightArrow, .shift)], .template(.bigOperator(.clockwiseIntegral, .none))),
            KeyBinding([integralPrefix, .code(KeyCodes.rightArrow)], .template(.bigOperator(.clockwiseIntegral, .under))),
            KeyBinding([integralPrefix, .code(KeyCodes.rightArrow, .control)], .template(.bigOperator(.clockwiseIntegral, .sub))),

            // Underbars and overbars: Cmd+^ (Cmd+Shift+6), then a key (K7 "Ctrl+^").
            KeyBinding([barPrefix, .char("~")], .template(.accent(.tilde))),
            KeyBinding([barPrefix, .digit("6")], .template(.accent(.hat))),
            KeyBinding([barPrefix, .digit("9")], .template(.accent(.arc))),
            KeyBinding([barPrefix, .letter("j")], .template(.box([.top, .right]))),
            KeyBinding([barPrefix, .char("-")], .template(.bar(.over))),
            KeyBinding([barPrefix, .letter("d")], .template(.bar(.overDouble))),
            KeyBinding([barPrefix, .char("_")], .template(.bar(.under))),
            KeyBinding([barPrefix, .letter("d", .shift)], .template(.bar(.underDouble))),
            KeyBinding([barPrefix, .code(KeyCodes.rightArrow)], .template(.accent(.overRightArrow))),
            KeyBinding([barPrefix, .code(KeyCodes.leftArrow)], .template(.accent(.overLeftArrow))),
            KeyBinding([barPrefix, .code(KeyCodes.rightArrow, .control)], .template(.accent(.overRightHarpoon))),
            KeyBinding([barPrefix, .code(KeyCodes.upArrow)], .template(.accent(.overDoubleArrow))),
            KeyBinding([barPrefix, .code(KeyCodes.rightArrow, .shift)], .template(.accent(.underRightArrow))),
            KeyBinding([barPrefix, .code(KeyCodes.leftArrow, .shift)], .template(.accent(.underLeftArrow))),
            KeyBinding([barPrefix, .code(KeyCodes.rightArrow, [.control, .shift])], .template(.accent(.underRightHarpoon))),
            KeyBinding([barPrefix, .code(KeyCodes.upArrow, .shift)], .template(.accent(.underDoubleArrow))),
            KeyBinding([barPrefix, .char("-", .control)], .template(.bar(.strikeHorizontal))),
            KeyBinding([barPrefix, .letter("x")], .template(.bar(.strikeX))),
            KeyBinding([barPrefix, .char("/")], .template(.bar(.strikeUp))),
            KeyBinding([barPrefix, .char("\\")], .template(.bar(.strikeDown))),

            // Matrices
            KeyBinding([matrixPrefix, .digit("2")], .matrix(rows: 2, columns: 2)),
            KeyBinding([matrixPrefix, .digit("3")], .matrix(rows: 3, columns: 3)),
            KeyBinding([matrixPrefix, .digit("4")], .matrix(rows: 4, columns: 4)),
            KeyBinding([matrixPrefix, .letter("n")], .matrixDialog),
            // Format > Matrix (verified Mac menu picture): ^M,A / B / L / R / D / ^D / C.
            KeyBinding([matrixPrefix, .letter("a")], .matrixEdit(.addRowAbove)),
            KeyBinding([matrixPrefix, .letter("b")], .matrixEdit(.addRowBelow)),
            KeyBinding([matrixPrefix, .letter("l")], .matrixEdit(.addColumnLeft)),
            KeyBinding([matrixPrefix, .letter("r")], .matrixEdit(.addColumnRight)),
            KeyBinding([matrixPrefix, .letter("d")], .matrixEdit(.deleteRow)),
            KeyBinding([matrixPrefix, .letter("d", .control)], .matrixEdit(.deleteColumn)),
            KeyBinding([matrixPrefix, .letter("c")], .changeMatrix),

            // Styles. Cmd+Shift+= arrives as Cmd+"+" (Shift applied to =).
            KeyBinding([.char("+", .command)], .style(.math)),
            KeyBinding([.letter("e", [.command, .shift])], .style(.text)),
            KeyBinding([.letter("f", [.command, .shift])], .style(.function)),
            KeyBinding([.letter("v", [.command, .shift])], .style(.variable)),
            KeyBinding([.letter("g", [.command, .shift])], .style(.greek)),
            KeyBinding([.letter("b", [.command, .shift])], .style(.vectorMatrix)),
            // User 1 / User 2: MathType 7 Mac Style menu (docs/reference/mathtype6-mac-ui.md section 4).
            KeyBinding([.letter("u", [.command, .shift])], .style(.user1)),
            KeyBinding([.letter("u", [.command, .shift, .option])], .style(.user2)),

            // Sizes
            KeyBinding([.char("<", .command)], .smaller),
            KeyBinding([.char(">", .command)], .larger),

            // Navigation
            KeyBinding([.code(KeyCodes.tab)], .nextSlot),
            KeyBinding([.code(KeyCodes.tab, .shift)], .previousSlot),
            KeyBinding([.letter("s", [.command, .shift])], .selectSlot),
            KeyBinding([.code(KeyCodes.leftArrow, [.command, .shift])], .skipLeft),
            KeyBinding([.code(KeyCodes.rightArrow, [.command, .shift])], .skipRight),
            KeyBinding([.code(KeyCodes.leftArrow, .command)], .nudge(.left)),
            KeyBinding([.code(KeyCodes.rightArrow, .command)], .nudge(.right)),
            KeyBinding([.code(KeyCodes.upArrow, .command)], .nudge(.up)),
            KeyBinding([.code(KeyCodes.downArrow, .command)], .nudge(.down)),
            // Fence alignment: Cmd+Shift+A goes to the next one (K7 Ctrl+Shift+A, #219).
            KeyBinding([.letter("a", [.command, .shift])], .rotateFenceAlignment),

            // Spaces
            KeyBinding([thinSpaceStroke], .thinSpace),
            KeyBinding([thickSpaceStroke], .thickSpace),
            KeyBinding([zeroSpaceStroke], .zeroSpace),
            KeyBinding([onePointSpaceStroke], .onePointSpace),
            // Cmd+K, 0-4: the same spaces by size (M5 p.103 "Alt. Keystroke"); 4 is the
            // only key for the em space.
            KeyBinding([symbolPrefix, .digit("0")], .zeroSpace),
            KeyBinding([symbolPrefix, .digit("1")], .onePointSpace),
            KeyBinding([symbolPrefix, .digit("2")], .thinSpace),
            KeyBinding([symbolPrefix, .digit("3")], .thickSpace),
            KeyBinding([symbolPrefix, .digit("4")], .emSpace),

            // Toolbar focus (M5 p.35, TB7; #354): Cmd+F5..F9 a part, Cmd+F10 then n tab n.
            // macOS conflict: Cmd+F5 is the system VoiceOver toggle, which the system takes
            // first when it is on. Kept as the 6.x key; Customize Keyboard can change it.
            KeyBinding([.code(KeyCodes.f5, .command)], .focusToolbar(.symbolPalettes)),
            KeyBinding([.code(KeyCodes.f6, .command)], .focusToolbar(.templatePalettes)),
            KeyBinding([.code(KeyCodes.f7, .command)], .focusToolbar(.smallBar)),
            KeyBinding([.code(KeyCodes.f8, .command)], .focusToolbar(.largeTabbedBar)),
            KeyBinding([.code(KeyCodes.f9, .command)], .focusToolbar(.smallTabbedBar)),
        ] + (1...9).map { n in
            KeyBinding([.code(KeyCodes.f10, .command), .digit(Character(String(n)))], .bringTabToFront(n - 1))
        } + symbolBindings,
        greekPrefix: greekPrefixStroke,
        // One-shots (M5 p.98): Cmd+B Vector-Matrix, Cmd+U User 1, Cmd+Option+U User 2 (#117).
        oneShots: [
            .letter("b", .command): .vectorMatrix,
            .letter("u", .command): .user1,
            .letter("u", [.command, .option]): .user2,
        ]
    )
}
