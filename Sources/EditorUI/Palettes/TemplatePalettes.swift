// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// Row 2: the 10 template palettes. Items and order: docs/reference/mathtype6-mac-ui.md
/// section 2 (MathType 7 order, Inferred). Grid shapes are Unknown (no picture of an open
/// template palette), so the column counts are ours.
///
/// Every item sends an `EditorCommand`; `pend` is for an item the editor cannot do yet.
enum TemplatePalettes {
    typealias I = PaletteIcon

    static let all: [Palette] = [
        fences, fractions, scripts, sums, integrals, bars, labeledArrows, products, matrices, boxes,
    ]

    static func cmd(_ name: String, _ icon: I, _ c: EditorCommand) -> PaletteItem { PaletteItem(name, icon, .command(c)) }
    static func pend(_ id: String, _ name: String, _ icon: I) -> PaletteItem { PaletteItem(name, icon, .pending(id)) }
    static func tpl(_ name: String, _ icon: I, _ k: TemplateKind) -> PaletteItem { cmd(name, icon, .template(k)) }

    static func palette(_ id: String, _ name: String, face: I, columns: Int, _ items: [PaletteItem]) -> Palette {
        Palette(id: id, name: name, kind: .template, face: face, columns: columns,
                gridConfidence: .unknown, itemsConfidence: .inferred, items: items)
    }

    static func f(_ l: String, _ r: String) -> I { .fence(l, r, .slot) }

    // MARK: 1 Fences (35)

    static let fences = palette("fences", "Fence templates",
        face: .row([f("(", ")"), f("[", "]")]), columns: 7, [
        cmd("Parentheses", f("(", ")"), .parentheses),
        cmd("Brackets", f("[", "]"), .brackets),
        cmd("Braces", f("{", "}"), .braces),
        tpl("Angle brackets", f("⟨", "⟩"), .fence(open: "⟨", close: "⟩")),
        cmd("Single vertical bars", f("|", "|"), .absoluteValue),
        tpl("Double vertical bars", f("‖", "‖"), .fence(open: "‖", close: "‖")),
        tpl("Floor brackets", f("⌊", "⌋"), .fence(open: "⌊", close: "⌋")),
        tpl("Ceiling brackets", f("⌈", "⌉"), .fence(open: "⌈", close: "⌉")),
        tpl("Interval brackets [ )", f("[", ")"), .fence(open: "[", close: ")")),
        tpl("Interval brackets ( ]", f("(", "]"), .fence(open: "(", close: "]")),
        tpl("Ket", f("|", "⟩"), .fence(open: "|", close: "⟩")),
        tpl("Bra", f("⟨", "|"), .fence(open: "⟨", close: "|")),
        tpl("Interval brackets ] [", f("]", "["), .fence(open: "]", close: "[")),
        tpl("Interval brackets [ [", f("[", "["), .fence(open: "[", close: "[")),
        tpl("Interval brackets ] ]", f("]", "]"), .fence(open: "]", close: "]")),
        tpl("Open brackets", f("⟦", "⟧"), .fence(open: "⟦", close: "⟧")),
        tpl("Left parenthesis", f("(", ""), .fence(open: "(", close: nil)),
        tpl("Right parenthesis", f("", ")"), .fence(open: nil, close: ")")),
        tpl("Left bracket", f("[", ""), .fence(open: "[", close: nil)),
        tpl("Right bracket", f("", "]"), .fence(open: nil, close: "]")),
        tpl("Left brace", f("{", ""), .fence(open: "{", close: nil)),
        tpl("Right brace", f("", "}"), .fence(open: nil, close: "}")),
        tpl("Left angle bracket", f("⟨", ""), .fence(open: "⟨", close: nil)),
        tpl("Right angle bracket", f("", "⟩"), .fence(open: nil, close: "⟩")),
        tpl("Left vertical bar", f("|", ""), .fence(open: "|", close: nil)),
        tpl("Right vertical bar", f("", "|"), .fence(open: nil, close: "|")),
        tpl("Left double bar", f("‖", ""), .fence(open: "‖", close: nil)),
        tpl("Right double bar", f("", "‖"), .fence(open: nil, close: "‖")),
        tpl("Left open bracket", f("⟦", ""), .fence(open: "⟦", close: nil)),
        tpl("Right open bracket", f("", "⟧"), .fence(open: nil, close: "⟧")),
        tpl("Bra-ket", .fence("⟨", "⟩", .row([.slot, .text("|"), .slot])), .braKet),
        tpl("Upper horizontal brace", .accent(.slot, "⏞", below: false, stretch: true), .accent(.overBrace)),
        tpl("Lower horizontal brace", .accent(.slot, "⏟", below: true, stretch: true), .accent(.underBrace)),
        tpl("Upper horizontal bracket", .accent(.slot, "⎴", below: false, stretch: true), .accent(.overBracket)),
        tpl("Lower horizontal bracket", .accent(.slot, "⎵", below: true, stretch: true), .accent(.underBracket)),
    ])

    // MARK: 2 Fractions and radicals (9)

    static let fractions = palette("fractions", "Fraction and radical templates",
        face: .row([.fraction(.slot, .slot, reduced: false), .radical(index: nil, .slot)]), columns: 5, [
        cmd("Full-size fraction", .fraction(.slot, .slot, reduced: false), .fraction),
        cmd("Reduced-size fraction", .fraction(.slot, .slot, reduced: true), .reducedFraction),
        cmd("Full-size diagonal fraction", .diagonal(.slot, .slot, reduced: false), .diagonalFraction),
        tpl("Reduced-size diagonal fraction", .diagonal(.slot, .slot, reduced: true), .reducedDiagonalFraction),
        cmd("Slash fraction", .row([.slot, .text("/"), .slot]), .slashFraction),
        cmd("Square root", .radical(index: nil, .slot), .squareRoot),
        cmd("Nth root", .radical(index: .slot, .slot), .nthRoot),
        tpl("Long division", .longDivision(quotient: false), .longDivision),
        tpl("Long division with quotient", .longDivision(quotient: true), .longDivisionWithQuotient),
    ])

    // MARK: 3 Subscripts and superscripts (15)

    static let big = I.scaled(.text("∑"), 1.2)
    static let scripts = palette("scripts", "Subscript and superscript templates",
        face: .row([.scripts(.slot, sup: .slot, sub: nil, pre: false), .scripts(.slot, sup: nil, sub: .slot, pre: false)]),
        columns: 5, [
        cmd("Superscript", .scripts(.slot, sup: .slot, sub: nil, pre: false), .superscript),
        cmd("Subscript", .scripts(.slot, sup: nil, sub: .slot, pre: false), .subscript),
        cmd("Subscript and superscript", .scripts(.slot, sup: .slot, sub: .slot, pre: false), .subSuperscript),
        tpl("Left superscript", .scripts(.slot, sup: .slot, sub: nil, pre: true), .leftSuperscript),
        tpl("Left subscript", .scripts(.slot, sup: nil, sub: .slot, pre: true), .leftSubscript),
        tpl("Left subscript and superscript", .scripts(.slot, sup: .slot, sub: .slot, pre: true), .leftSubSuperscript),
        tpl("Over-script", .limits(.slot, over: .slot, under: nil), .limit(.over)),
        tpl("Under-script", .limits(.slot, over: nil, under: .slot), .limit(.under)),
        tpl("Over- and under-script", .limits(.slot, over: .slot, under: .slot), .limit(.overUnder)),
        tpl("Big operator, superscript limit", .scripts(.box(.slot, .all), sup: .slot, sub: nil, pre: false), .largeOperator(.sup)),
        tpl("Big operator, subscript limit", .scripts(.box(.slot, .all), sup: nil, sub: .slot, pre: false), .largeOperator(.sub)),
        tpl("Big operator, subscript and superscript limits", .scripts(.box(.slot, .all), sup: .slot, sub: .slot, pre: false), .largeOperator(.subSup)),
        tpl("Big operator, upper limit", .limits(.box(.slot, .all), over: .slot, under: nil), .largeOperator(.over)),
        tpl("Big operator, lower limit", .limits(.box(.slot, .all), over: nil, under: .slot), .largeOperator(.under)),
        tpl("Big operator, upper and lower limits", .limits(.box(.slot, .all), over: .slot, under: .slot), .largeOperator(.overUnder)),
    ])

    // MARK: Big operator families

    enum LimitForm: CaseIterable {
        case none, under, underOver, sub, subSup

        var label: String {
            switch self {
            case .none: "no limits"
            case .under: "lower limit"
            case .underOver: "upper and lower limits"
            case .sub: "subscript limit"
            case .subSup: "subscript and superscript limits"
            }
        }

        var limits: Limits {
            switch self {
            case .none: .none
            case .under: .under
            case .underOver: .underOver
            case .sub: .sub
            case .subSup: .subSup
            }
        }

        func icon(_ op: String) -> I {
            let o = I.scaled(.text(op), 1.25)
            let body: I
            switch self {
            case .none: body = o
            case .under: body = .limits(o, over: nil, under: .slot)
            case .underOver: body = .limits(o, over: .slot, under: .slot)
            case .sub: body = .scripts(o, sup: nil, sub: .slot, pre: false)
            case .subSup: body = .scripts(o, sup: .slot, sub: .slot, pre: false)
            }
            return .row([body, .slot])
        }
    }

    /// The items of one big operator, one per limit form. `command` names a form that has its
    /// own shortcut command (so the tooltip shows the shortcut); the rest send `.template`.
    static func family(_ op: BigOperator, _ name: String, _ forms: [LimitForm],
                       command: (LimitForm) -> EditorCommand? = { _ in nil }) -> [PaletteItem] {
        forms.map { form in
            let label = "\(name), \(form.label)"
            let icon = form.icon(String(Character(op.scalar)))
            return cmd(label, icon, command(form) ?? .template(.bigOperator(op, form.limits)))
        }
    }

    // MARK: 4 Sums (5)

    static let sums = palette("sums", "Summation templates",
        face: .row([LimitForm.none.icon("∑"), LimitForm.underOver.icon("∑")]), columns: 5,
        family(.sum, "Summation", [.none, .under, .underOver, .sub, .subSup]) {
            $0 == .underOver ? .sumWithLimits : nil
        })

    // MARK: 5 Integrals (26)

    static let integrals = palette("integrals", "Integral templates",
        face: .row([LimitForm.subSup.icon("∫"), LimitForm.none.icon("∮")]), columns: 6,
        family(.integral, "Integral", [.none, .underOver, .subSup, .under, .sub]) {
            $0 == .subSup ? .integralWithLimits : nil
        }
        + family(.doubleIntegral, "Double integral", [.none, .under, .sub])
        + family(.tripleIntegral, "Triple integral", [.none, .under, .sub])
        + family(.contourIntegral, "Contour integral", [.none, .under, .sub])
        + family(.areaIntegral, "Area integral", [.none, .under, .sub])
        + family(.volumeIntegral, "Volume integral", [.none, .under, .sub])
        + family(.counterClockwiseIntegral, "Counter-clockwise contour integral", [.none, .under, .sub])
        + family(.clockwiseIntegral, "Clockwise contour integral", [.none, .under, .sub]))

    // MARK: 6 Underbars and overbars (20)

    static func over(_ m: String) -> I { .accent(.slot, m, below: false, stretch: true) }
    static func under(_ m: String) -> I { .accent(.slot, m, below: true, stretch: true) }

    static let bars = palette("bars", "Underbar and overbar templates",
        face: .row([.lines(.slot, .over), .lines(.slot, .under)]), columns: 5, [
        tpl("Tilde", over("˜"), .accent(.tilde)),
        tpl("Hat", over("ˆ"), .accent(.hat)),
        tpl("Arc", over("⌢"), .accent(.arc)),
        tpl("Joint status", .box(.slot, [.top, .right]), .box([.top, .right])),
        tpl("Over-bar", .lines(.slot, .over), .bar(.over)),
        tpl("Double over-bar", .lines(.slot, .overDouble), .bar(.overDouble)),
        tpl("Under-bar", .lines(.slot, .under), .bar(.under)),
        tpl("Double under-bar", .lines(.slot, .underDouble), .bar(.underDouble)),
        tpl("Right arrow over", over("→"), .accent(.overRightArrow)),
        tpl("Left arrow over", over("←"), .accent(.overLeftArrow)),
        tpl("Right harpoon over", over("⇀"), .accent(.overRightHarpoon)),
        tpl("Double-headed arrow over", over("↔"), .accent(.overDoubleArrow)),
        tpl("Right arrow under", under("→"), .accent(.underRightArrow)),
        tpl("Left arrow under", under("←"), .accent(.underLeftArrow)),
        tpl("Right harpoon under", under("⇀"), .accent(.underRightHarpoon)),
        tpl("Double-headed arrow under", under("↔"), .accent(.underDoubleArrow)),
        tpl("Horizontal strike", .lines(.slot, .strikeHorizontal), .bar(.strikeHorizontal)),
        tpl("X strike", .lines(.slot, .strikeX), .bar(.strikeX)),
        tpl("Up diagonal strike", .lines(.slot, .strikeUp), .bar(.strikeUp)),
        tpl("Down diagonal strike", .lines(.slot, .strikeDown), .bar(.strikeDown)),
    ])

    // MARK: 7 Labeled arrows (27)

    static let arrowKinds: [(kind: ArrowKind, glyph: String, name: String)] = [
        (.right, "⟶", "Right arrow"), (.left, "⟵", "Left arrow"), (.both, "⟷", "Double-headed arrow"),
        (.double, "⇄", "Double arrows"), (.largeOverSmall, "⥂", "Large over small arrows"),
        (.smallOverLarge, "⥄", "Small over large arrows"), (.harpoons, "⇌", "Harpoons"),
        (.largeOverSmallHarpoon, "⥬", "Large over small harpoons"),
        (.smallOverLargeHarpoon, "⥭", "Small over large harpoons"),
    ]

    static let labeledArrows = palette("labeledArrows", "Labeled arrow templates",
        face: .row([.limits(.text("⟶"), over: .slot, under: nil), .limits(.text("⟵"), over: nil, under: .slot)]),
        columns: 6,
        arrowKinds.flatMap { k in [
            tpl("\(k.name), upper label", .limits(.text(k.glyph), over: .slot, under: nil), .labeledArrow(k.kind, .upper)),
            tpl("\(k.name), lower label", .limits(.text(k.glyph), over: nil, under: .slot), .labeledArrow(k.kind, .lower)),
            tpl("\(k.name), upper and lower labels", .limits(.text(k.glyph), over: .slot, under: .slot), .labeledArrow(k.kind, .both)),
        ] })

    // MARK: 8 Products and set theory (20)

    static let products = palette("products", "Product and set theory templates",
        face: .row([LimitForm.underOver.icon("∏"), LimitForm.underOver.icon("⋃")]), columns: 5,
        family(.product, "Product", LimitForm.allCases)
        + family(.coproduct, "Coproduct", LimitForm.allCases)
        + family(.intersection, "Intersection", LimitForm.allCases)
        + family(.union, "Union", LimitForm.allCases))

    // MARK: 9 Matrices (12)

    static func m(_ r: Int, _ c: Int) -> PaletteItem {
        cmd("\(r) by \(c) matrix", .grid(rows: r, columns: c), .matrix(rows: r, columns: c))
    }

    static let matrices = palette("matrices", "Matrix templates",
        face: .row([.grid(rows: 1, columns: 3), .grid(rows: 3, columns: 3)]), columns: 6, [
        m(1, 2), m(2, 1), m(2, 2), m(1, 3), m(3, 1), m(3, 3), m(1, 4), m(4, 1), m(4, 4),
        cmd("Variable-size row", .row([.slot, .slot, .text("⋯"), .slot]), .vectorDialog(row: true)),
        cmd("Variable-size column", .grid(rows: 3, columns: 1), .vectorDialog(row: false)),
        cmd("Variable-size matrix or table", .box(.grid(rows: 2, columns: 2), .all), .matrixDialog),
    ])

    // MARK: 10 Boxes (5)

    static let boxes = palette("boxes", "Box templates",
        face: .row([.box(.slot, [.bottom, .left]), .box(.slot, [.bottom, .right])]), columns: 5, [
        tpl("Box, top and left", .box(.slot, [.top, .left]), .box([.top, .left])),
        tpl("Box, top and right", .box(.slot, [.top, .right]), .box([.top, .right])),
        tpl("Box, bottom and left", .box(.slot, [.bottom, .left]), .box([.bottom, .left])),
        tpl("Box, bottom and right", .box(.slot, [.bottom, .right]), .box([.bottom, .right])),
        tpl("Full box", .box(.slot, .all), .box(.all)),
    ])
}
