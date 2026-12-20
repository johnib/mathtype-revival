import MathCore

/// Row 2: the 10 template palettes. Items and order: docs/reference/mathtype6-mac-ui.md
/// section 2 (MathType 7 order, Inferred). Grid shapes are Unknown (no picture of an open
/// template palette), so the column counts are ours.
///
/// A template with an `EditorCommand` sends it; the rest are `.pending` until the
/// editor has the template (M2/M4).
enum TemplatePalettes {
    typealias I = PaletteIcon

    static let all: [Palette] = [
        fences, fractions, scripts, sums, integrals, bars, labeledArrows, products, matrices, boxes,
    ]

    static func cmd(_ name: String, _ icon: I, _ c: EditorCommand) -> PaletteItem { PaletteItem(name, icon, .command(c)) }
    static func pend(_ id: String, _ name: String, _ icon: I) -> PaletteItem { PaletteItem(name, icon, .pending(id)) }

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
        pend("fence.angle", "Angle brackets", f("⟨", "⟩")),
        cmd("Single vertical bars", f("|", "|"), .absoluteValue),
        pend("fence.doubleBar", "Double vertical bars", f("‖", "‖")),
        pend("fence.floor", "Floor brackets", f("⌊", "⌋")),
        pend("fence.ceiling", "Ceiling brackets", f("⌈", "⌉")),
        pend("fence.interval1", "Interval brackets [ )", f("[", ")")),
        pend("fence.interval2", "Interval brackets ( ]", f("(", "]")),
        pend("fence.ket", "Ket", f("|", "⟩")),
        pend("fence.bra", "Bra", f("⟨", "|")),
        pend("fence.interval3", "Interval brackets ] [", f("]", "[")),
        pend("fence.interval4", "Interval brackets [ [", f("[", "[")),
        pend("fence.interval5", "Interval brackets ] ]", f("]", "]")),
        pend("fence.whiteSquare", "Open brackets", f("⟦", "⟧")),
        pend("fence.leftParen", "Left parenthesis", f("(", "")),
        pend("fence.rightParen", "Right parenthesis", f("", ")")),
        pend("fence.leftBracket", "Left bracket", f("[", "")),
        pend("fence.rightBracket", "Right bracket", f("", "]")),
        pend("fence.leftBrace", "Left brace", f("{", "")),
        pend("fence.rightBrace", "Right brace", f("", "}")),
        pend("fence.leftAngle", "Left angle bracket", f("⟨", "")),
        pend("fence.rightAngle", "Right angle bracket", f("", "⟩")),
        pend("fence.leftBar", "Left vertical bar", f("|", "")),
        pend("fence.rightBar", "Right vertical bar", f("", "|")),
        pend("fence.leftDoubleBar", "Left double bar", f("‖", "")),
        pend("fence.rightDoubleBar", "Right double bar", f("", "‖")),
        pend("fence.leftWhiteSquare", "Left open bracket", f("⟦", "")),
        pend("fence.rightWhiteSquare", "Right open bracket", f("", "⟧")),
        pend("fence.braKet", "Bra-ket", .fence("⟨", "⟩", .row([.slot, .text("|"), .slot]))),
        pend("fence.overBrace", "Upper horizontal brace", .accent(.slot, "⏞", below: false, stretch: true)),
        pend("fence.underBrace", "Lower horizontal brace", .accent(.slot, "⏟", below: true, stretch: true)),
        pend("fence.overBracket", "Upper horizontal bracket", .accent(.slot, "⎴", below: false, stretch: true)),
        pend("fence.underBracket", "Lower horizontal bracket", .accent(.slot, "⎵", below: true, stretch: true)),
    ])

    // MARK: 2 Fractions and radicals (9)

    static let fractions = palette("fractions", "Fraction and radical templates",
        face: .row([.fraction(.slot, .slot, reduced: false), .radical(index: nil, .slot)]), columns: 5, [
        cmd("Full-size fraction", .fraction(.slot, .slot, reduced: false), .fraction),
        cmd("Reduced-size fraction", .fraction(.slot, .slot, reduced: true), .reducedFraction),
        cmd("Full-size diagonal fraction", .diagonal(.slot, .slot, reduced: false), .diagonalFraction),
        pend("fraction.reducedDiagonal", "Reduced-size diagonal fraction", .diagonal(.slot, .slot, reduced: true)),
        cmd("Slash fraction", .row([.slot, .text("/"), .slot]), .slashFraction),
        cmd("Square root", .radical(index: nil, .slot), .squareRoot),
        cmd("Nth root", .radical(index: .slot, .slot), .nthRoot),
        pend("radical.longDivision", "Long division", .longDivision(quotient: false)),
        pend("radical.longDivisionQuotient", "Long division with quotient", .longDivision(quotient: true)),
    ])

    // MARK: 3 Subscripts and superscripts (15)

    static let big = I.scaled(.text("∑"), 1.2)
    static let scripts = palette("scripts", "Subscript and superscript templates",
        face: .row([.scripts(.slot, sup: .slot, sub: nil, pre: false), .scripts(.slot, sup: nil, sub: .slot, pre: false)]),
        columns: 5, [
        cmd("Superscript", .scripts(.slot, sup: .slot, sub: nil, pre: false), .superscript),
        cmd("Subscript", .scripts(.slot, sup: nil, sub: .slot, pre: false), .subscript),
        cmd("Subscript and superscript", .scripts(.slot, sup: .slot, sub: .slot, pre: false), .subSuperscript),
        pend("script.leftSup", "Left superscript", .scripts(.slot, sup: .slot, sub: nil, pre: true)),
        pend("script.leftSub", "Left subscript", .scripts(.slot, sup: nil, sub: .slot, pre: true)),
        pend("script.leftSubSup", "Left subscript and superscript", .scripts(.slot, sup: .slot, sub: .slot, pre: true)),
        pend("script.over", "Over-script", .limits(.slot, over: .slot, under: nil)),
        pend("script.under", "Under-script", .limits(.slot, over: nil, under: .slot)),
        pend("script.overUnder", "Over- and under-script", .limits(.slot, over: .slot, under: .slot)),
        pend("bigop.sup", "Big operator, superscript limit", .scripts(.box(.slot, .all), sup: .slot, sub: nil, pre: false)),
        pend("bigop.sub", "Big operator, subscript limit", .scripts(.box(.slot, .all), sup: nil, sub: .slot, pre: false)),
        pend("bigop.subSup", "Big operator, subscript and superscript limits", .scripts(.box(.slot, .all), sup: .slot, sub: .slot, pre: false)),
        pend("bigop.over", "Big operator, upper limit", .limits(.box(.slot, .all), over: .slot, under: nil)),
        pend("bigop.under", "Big operator, lower limit", .limits(.box(.slot, .all), over: nil, under: .slot)),
        pend("bigop.overUnder", "Big operator, upper and lower limits", .limits(.box(.slot, .all), over: .slot, under: .slot)),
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

        var id: String {
            switch self {
            case .none: "none"
            case .under: "under"
            case .underOver: "underOver"
            case .sub: "sub"
            case .subSup: "subSup"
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

    static func family(_ id: String, _ op: String, _ name: String, _ forms: [LimitForm],
                       command: (LimitForm) -> EditorCommand? = { _ in nil }) -> [PaletteItem] {
        forms.map { form in
            let label = "\(name), \(form.label)"
            let icon = form.icon(op)
            if let c = command(form) { return cmd(label, icon, c) }
            return pend("\(id).\(form.id)", label, icon)
        }
    }

    // MARK: 4 Sums (5)

    static let sums = palette("sums", "Summation templates",
        face: .row([LimitForm.none.icon("∑"), LimitForm.underOver.icon("∑")]), columns: 5,
        family("sum", "∑", "Summation", [.none, .under, .underOver, .sub, .subSup]) {
            $0 == .underOver ? .sumWithLimits : nil
        })

    // MARK: 5 Integrals (26)

    static let integrals = palette("integrals", "Integral templates",
        face: .row([LimitForm.subSup.icon("∫"), LimitForm.none.icon("∮")]), columns: 6,
        family("integral", "∫", "Integral", [.none, .underOver, .subSup, .under, .sub]) {
            $0 == .subSup ? .integralWithLimits : nil
        }
        + family("integral.double", "∬", "Double integral", [.none, .under, .sub])
        + family("integral.triple", "∭", "Triple integral", [.none, .under, .sub])
        + family("integral.contour", "∮", "Contour integral", [.none, .under, .sub])
        + family("integral.area", "∯", "Area integral", [.none, .under, .sub])
        + family("integral.volume", "∰", "Volume integral", [.none, .under, .sub])
        + family("integral.counterClockwise", "∲", "Counter-clockwise contour integral", [.none, .under, .sub])
        + family("integral.clockwise", "∳", "Clockwise contour integral", [.none, .under, .sub]))

    // MARK: 6 Underbars and overbars (20)

    static func over(_ m: String) -> I { .accent(.slot, m, below: false, stretch: true) }
    static func under(_ m: String) -> I { .accent(.slot, m, below: true, stretch: true) }

    static let bars = palette("bars", "Underbar and overbar templates",
        face: .row([.lines(.slot, .over), .lines(.slot, .under)]), columns: 5, [
        pend("bar.tilde", "Tilde", over("˜")),
        pend("bar.hat", "Hat", over("ˆ")),
        pend("bar.arc", "Arc", over("⌢")),
        pend("bar.joint", "Joint status", .box(.slot, [.top, .right])),
        pend("bar.over", "Over-bar", .lines(.slot, .over)),
        pend("bar.overDouble", "Double over-bar", .lines(.slot, .overDouble)),
        pend("bar.under", "Under-bar", .lines(.slot, .under)),
        pend("bar.underDouble", "Double under-bar", .lines(.slot, .underDouble)),
        pend("bar.overRight", "Right arrow over", over("→")),
        pend("bar.overLeft", "Left arrow over", over("←")),
        pend("bar.overHarpoon", "Right harpoon over", over("⇀")),
        pend("bar.overBoth", "Double-headed arrow over", over("↔")),
        pend("bar.underRight", "Right arrow under", under("→")),
        pend("bar.underLeft", "Left arrow under", under("←")),
        pend("bar.underHarpoon", "Right harpoon under", under("⇀")),
        pend("bar.underBoth", "Double-headed arrow under", under("↔")),
        pend("bar.strikeMid", "Horizontal strike", .lines(.slot, .strikeHorizontal)),
        pend("bar.strikeX", "X strike", .lines(.slot, .strikeX)),
        pend("bar.strikeUp", "Up diagonal strike", .lines(.slot, .strikeUp)),
        pend("bar.strikeDown", "Down diagonal strike", .lines(.slot, .strikeDown)),
    ])

    // MARK: 7 Labeled arrows (27)

    static let arrowKinds: [(id: String, glyph: String, name: String)] = [
        ("right", "⟶", "Right arrow"), ("left", "⟵", "Left arrow"), ("both", "⟷", "Double-headed arrow"),
        ("double", "⇄", "Double arrows"), ("largeOverSmall", "⥂", "Large over small arrows"),
        ("smallOverLarge", "⥄", "Small over large arrows"), ("harpoons", "⇌", "Harpoons"),
        ("largeOverSmallHarpoon", "⥬", "Large over small harpoons"),
        ("smallOverLargeHarpoon", "⥭", "Small over large harpoons"),
    ]

    static let labeledArrows = palette("labeledArrows", "Labeled arrow templates",
        face: .row([.limits(.text("⟶"), over: .slot, under: nil), .limits(.text("⟵"), over: nil, under: .slot)]),
        columns: 6,
        arrowKinds.flatMap { k in [
            pend("arrow.\(k.id).upper", "\(k.name), upper label", .limits(.text(k.glyph), over: .slot, under: nil)),
            pend("arrow.\(k.id).lower", "\(k.name), lower label", .limits(.text(k.glyph), over: nil, under: .slot)),
            pend("arrow.\(k.id).both", "\(k.name), upper and lower labels", .limits(.text(k.glyph), over: .slot, under: .slot)),
        ] })

    // MARK: 8 Products and set theory (20)

    static let products = palette("products", "Product and set theory templates",
        face: .row([LimitForm.underOver.icon("∏"), LimitForm.underOver.icon("⋃")]), columns: 5,
        family("product", "∏", "Product", LimitForm.allCases)
        + family("coproduct", "∐", "Coproduct", LimitForm.allCases)
        + family("intersection", "⋂", "Intersection", LimitForm.allCases)
        + family("union", "⋃", "Union", LimitForm.allCases))

    // MARK: 9 Matrices (12)

    static func m(_ r: Int, _ c: Int) -> PaletteItem {
        cmd("\(r) by \(c) matrix", .grid(rows: r, columns: c), .matrix(rows: r, columns: c))
    }

    static let matrices = palette("matrices", "Matrix templates",
        face: .row([.grid(rows: 1, columns: 3), .grid(rows: 3, columns: 3)]), columns: 6, [
        m(1, 2), m(2, 1), m(2, 2), m(1, 3), m(3, 1), m(3, 3), m(1, 4), m(4, 1), m(4, 4),
        pend("matrix.variableRow", "Variable-size row", .row([.slot, .slot, .text("⋯"), .slot])),
        pend("matrix.variableColumn", "Variable-size column", .grid(rows: 3, columns: 1)),
        cmd("Variable-size matrix or table", .box(.grid(rows: 2, columns: 2), .all), .matrixDialog),
    ])

    // MARK: 10 Boxes (5)

    static let boxes = palette("boxes", "Box templates",
        face: .row([.box(.slot, [.bottom, .left]), .box(.slot, [.bottom, .right])]), columns: 5, [
        pend("box.topLeft", "Box, top and left", .box(.slot, [.top, .left])),
        pend("box.topRight", "Box, top and right", .box(.slot, [.top, .right])),
        pend("box.bottomLeft", "Box, bottom and left", .box(.slot, [.bottom, .left])),
        pend("box.bottomRight", "Box, bottom and right", .box(.slot, [.bottom, .right])),
        pend("box.full", "Full box", .box(.slot, .all)),
    ])
}
