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

    public init(bindings: [KeyBinding], greekPrefix: KeyStroke) {
        self.bindings = bindings
        self.greekPrefix = greekPrefix
    }

    /// All prefix strokes: first strokes of two-stroke bindings, plus the Greek prefix.
    public var prefixes: Set<KeyStroke> {
        Set(bindings.filter { $0.sequence.count > 1 }.map { $0.sequence[0] }).union([greekPrefix])
    }
}

public extension KeyBindingTable {
    // Prefix strokes.
    static let templatePrefix = KeyStroke.letter("t", .command)     // ⌘T
    static let matrixPrefix = KeyStroke.letter("m", .control)       // ⌃M (Control on Mac too, verified)
    static let greekPrefixStroke = KeyStroke.letter("g", .command)  // ⌘G

    // Spaces. macOS conflict: Control+Space is the system shortcut "Select the
    // previous input source" (System Settings > Keyboard > Keyboard Shortcuts >
    // Input Sources), and the system takes it before the app when it is on.
    // The old spec value Cmd+Space is Spotlight. Kept as data so a preference
    // can change them.
    static let thinSpaceStroke = KeyStroke.code(KeyCodes.space, .control)            // ⌃Space
    static let thickSpaceStroke = KeyStroke.code(KeyCodes.space, [.control, .shift]) // ⌃⇧Space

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
            KeyBinding([.code(KeyCodes.leftArrow, .command)], .nudge(.left)),
            KeyBinding([.code(KeyCodes.rightArrow, .command)], .nudge(.right)),
            KeyBinding([.code(KeyCodes.upArrow, .command)], .nudge(.up)),
            KeyBinding([.code(KeyCodes.downArrow, .command)], .nudge(.down)),

            // Spaces
            KeyBinding([thinSpaceStroke], .thinSpace),
            KeyBinding([thickSpaceStroke], .thickSpace),
        ],
        greekPrefix: greekPrefixStroke
    )
}
