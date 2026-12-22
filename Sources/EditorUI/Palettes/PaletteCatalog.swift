// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// The MathType 6.x Mac toolbar as data: row 1 (symbol palettes), row 2 (template
/// palettes), the small bar and the tabbed bar.
///
/// Source: docs/reference/mathtype6-mac-ui.md sections 1-3. Item order is the
/// popup reading order (left to right, then down). Where the reference says
/// Unknown, the data says `.unknown` and the contents are our placeholder.
public enum PaletteCatalog {
    /// Row 1, in toolbar order.
    public static let symbolPalettes: [Palette] = [
        relational, spaces, embellishments, operators, arrows,
        logical, setTheory, miscellaneous, greekLower, greekUpper,
    ]
    /// Row 2, in toolbar order.
    public static var templatePalettes: [Palette] { TemplatePalettes.all }
    /// Row 3, 18 cells.
    public static var smallBar: [PaletteItem] { Bars.smallBar }
    /// The 9 tabs of the tabbed bar.
    public static var tabs: [BarTab] { Bars.tabs }

    /// Every item of the toolbar (palettes, small bar, tabs).
    public static var allItems: [PaletteItem] {
        (symbolPalettes + templatePalettes).flatMap(\.items) + smallBar
            + tabs.flatMap { $0.large + $0.small }
    }

    // MARK: Helpers

    /// A symbol that inserts itself with the Math (automatic) style.
    static func sym(_ c: Unicode.Scalar, _ name: String, style: Style? = nil) -> PaletteItem {
        PaletteItem(name, .text(String(c)), .insert(c, style: style))
    }

    /// A Greek letter: uses the Cmd+G command when it has a key, else inserts.
    static func greek(_ c: Character, _ name: String) -> PaletteItem {
        let s = c.unicodeScalars.first!
        let style: Style = (0x391...0x3A9).contains(s.value) || s.value == 0x3D2 ? .ucGreek : .lcGreek
        let action: PaletteAction = GreekKeyMap.reverse[c] != nil
            ? .command(.greekCharacter(c)) : .insert(s, style: style)
        return PaletteItem(name, .text(String(c)), action)
    }

    static func pending(_ id: String, _ name: String, _ icon: PaletteIcon) -> PaletteItem {
        PaletteItem(name, icon, .pending(id))
    }

    // MARK: Row 1

    static let relational = Palette(
        id: "relational", name: "Relational symbols", kind: .symbol, face: .text("≤≠≈"),
        columns: 6, gridConfidence: .unknown, itemsConfidence: .inferred,
        items: [
            sym("≤", "Less than or equal to"), sym("≥", "Greater than or equal to"),
            sym("≪", "Much less than"), sym("≫", "Much greater than"),
            sym("≺", "Precedes"), sym("≻", "Succeeds"),
            sym("\u{22B2}", "Normal subgroup of"), sym("\u{22B3}", "Contains as normal subgroup"),
            sym("∼", "Similar to"), sym("≈", "Almost equal to"),
            sym("≃", "Asymptotically equal to"), sym("≅", "Approximately equal to"),
            sym("≠", "Not equal to"), sym("≡", "Identical to"),
            sym("≜", "Delta equal to"), sym("≙", "Estimates"),
            sym("≐", "Approaches the limit"), sym("∝", "Proportional to"),
        ])

    static let spaces = Palette(
        id: "spaces", name: "Spaces and ellipses", kind: .symbol,
        face: .row([.text("∆"), .italic("ab"), .text("∴")]),
        columns: 4, gridConfidence: .inferred, itemsConfidence: .inferred,
        items: [
            pending("space.alignmentMark", "Alignment mark", .row([.italic("a"), .text("⊥"), .italic("b")])),
            PaletteItem("Zero space", .space(0), .command(.zeroSpace)),
            PaletteItem("1-point space", .space(0.08), .command(.onePointSpace)),
            PaletteItem("Thin space", .space(1.0 / 6), .command(.thinSpace)),
            PaletteItem("Thick space", .space(1.0 / 3), .command(.thickSpace)),
            PaletteItem("Em space", .space(1), .command(.emSpace)),
            sym("…", "Horizontal ellipsis"), sym("⋯", "Math-axis ellipsis"),
            sym("⋮", "Vertical ellipsis"), sym("⋰", "Up-right diagonal ellipsis"),
            sym("⋱", "Down-right diagonal ellipsis"),
        ])

    /// An embellishment item: adds the mark to the character left of the insertion point.
    static func emb(_ id: String, _ name: String, _ icon: PaletteIcon) -> PaletteItem {
        if id == "removeAll" { return PaletteItem(name, icon, .command(.removeEmbellishments)) }
        guard let e = Embellishment(rawValue: id) else { return pending("embellishment." + id, name, icon) }
        return PaletteItem(name, icon, .command(.embellish(e)))
    }

    static func over(_ mark: String, stretch: Bool = false) -> PaletteIcon {
        .accent(.slot, mark, below: false, stretch: stretch)
    }

    static func under(_ mark: String, stretch: Bool = false) -> PaletteIcon {
        .accent(.slot, mark, below: true, stretch: stretch)
    }

    static let embellishments = Palette(
        id: "embellishments", name: "Embellishments", kind: .symbol,
        face: .row([over("˙"), over("→", stretch: true), over("¨")]),
        columns: 5, gridConfidence: .unknown, itemsConfidence: .inferred,
        items: [
            emb("removeAll", "Remove all embellishments", .t("▫")),
            emb("prime", "Prime", .t("▫′")), emb("doublePrime", "Double prime", .t("▫″")),
            emb("triplePrime", "Triple prime", .t("▫‴")), emb("backPrime", "Back prime", .t("‵▫")),
            emb("not", "Not", .lines(.slot, .strikeUp)),
            emb("strikeThrough", "Strike-through", .lines(.slot, .strikeHorizontal)),
            emb("crossOut", "Cross-out", .lines(.slot, .strikeX)),
            emb("slashUp", "Slash (up)", .lines(.slot, .strikeUp)),
            emb("slashDown", "Slash (down)", .lines(.slot, .strikeDown)),
            emb("dot", "Single dot", over("˙")), emb("dot2", "Double dot", over("¨")),
            emb("dot3", "Triple dot", over("⃛")), emb("dot4", "Quad dot", over("⃜")),
            emb("underDot", "Under single dot", under(".")), emb("underDot2", "Under double dot", under("..")),
            emb("underDot3", "Under triple dot", under("...")), emb("underDot4", "Under quad dot", under("....")),
            emb("overBar", "Over-bar", .lines(.slot, .over)), emb("tilde", "Tilde", over("˜", stretch: true)),
            emb("arcFrown", "Arc (frown)", over("⌢", stretch: true)), emb("arcSmile", "Arc (smile)", over("⌣", stretch: true)),
            emb("hat", "Hat", over("ˆ", stretch: true)), emb("underBar", "Under-bar", .lines(.slot, .under)),
            emb("underTilde", "Under tilde", under("˜", stretch: true)),
            emb("underArcFrown", "Under arc (frown)", under("⌢", stretch: true)),
            emb("underArcSmile", "Under arc (smile)", under("⌣", stretch: true)),
            emb("rightArrow", "Right arrow", over("→", stretch: true)),
            emb("leftArrow", "Left arrow", over("←", stretch: true)),
            emb("doubleArrow", "Double-headed arrow", over("↔", stretch: true)),
            emb("rightHarpoon", "Right harpoon", over("⇀", stretch: true)),
            emb("leftHarpoon", "Left harpoon", over("↼", stretch: true)),
            emb("underRightArrow", "Under right arrow", under("→", stretch: true)),
            emb("underLeftArrow", "Under left arrow", under("←", stretch: true)),
            emb("underDoubleArrow", "Under double-headed arrow", under("↔", stretch: true)),
            emb("underRightHarpoon", "Under right harpoon", under("⇀", stretch: true)),
            emb("underLeftHarpoon", "Under left harpoon", under("↼", stretch: true)),
        ])

    /// Verified 4 x 4 grid (Mac 6.0 picture).
    static let operators = Palette(
        id: "operators", name: "Operator symbols", kind: .symbol, face: .text("±•⊗"),
        columns: 4, gridConfidence: .verified, itemsConfidence: .verified,
        items: [
            sym("±", "Plus or minus"), sym("∓", "Minus or plus"), sym("×", "Times"), sym("∗", "Asterisk operator"),
            sym("÷", "Divide"), sym("⊕", "Circled plus"), sym("⊗", "Circled times"), sym("⊙", "Circled dot"),
            sym("⋅", "Dot operator"), sym("∙", "Medium dot"), sym("•", "Bullet"), sym("∘", "Ring operator"),
            sym("⟨", "Left angle bracket"), sym("⟩", "Right angle bracket"),
            sym("⟦", "Left white square bracket"), sym("⟧", "Right white square bracket"),
        ])

    static let arrows = Palette(
        id: "arrows", name: "Arrow symbols", kind: .symbol, face: .text("→⇔↓"),
        columns: 6, gridConfidence: .unknown, itemsConfidence: .inferred,
        items: [
            sym("↔", "Left-right arrow"), sym("→", "Right arrow"), sym("←", "Left arrow"),
            sym("↕", "Up-down arrow"), sym("↑", "Up arrow"), sym("↓", "Down arrow"),
            sym("⇔", "Double left-right arrow"), sym("⇒", "Double right arrow"), sym("⇐", "Double left arrow"),
            sym("⇕", "Double up-down arrow"), sym("⇑", "Double up arrow"), sym("⇓", "Double down arrow"),
            sym("⤢", "North-east and south-west arrow"), sym("↗", "North-east arrow"), sym("↙", "South-west arrow"),
            sym("⤡", "North-west and south-east arrow"), sym("↘", "South-east arrow"), sym("↖", "North-west arrow"),
            sym("⇄", "Right arrow over left arrow"),
            sym("⥂", "Right arrow over short left arrow"), sym("⥄", "Short right arrow over left arrow"),
            sym("⇌", "Right harpoon over left harpoon"),
            sym("⥬", "Right harpoon over long dash"), sym("⥭", "Right harpoon below long dash"),
            sym("↦", "Maps to"), sym("↵", "Carriage return"),
        ])

    static let logical = Palette(
        id: "logical", name: "Logical symbols", kind: .symbol, face: .text("∴∀∃"),
        columns: 4, gridConfidence: .unknown, itemsConfidence: .inferred,
        items: [
            sym("∴", "Therefore"), sym("∵", "Because"), sym("∍", "Small contains as member"), sym("∃", "There exists"),
            sym("∀", "For all"), sym("¬", "Not"), sym("∧", "Logical and"), sym("∨", "Logical or"),
        ])

    static let setTheory = Palette(
        id: "setTheory", name: "Set theory symbols", kind: .symbol, face: .text("∉∩⊂"),
        columns: 6, gridConfidence: .unknown, itemsConfidence: .inferred,
        items: [
            sym("∈", "Element of"), sym("∉", "Not an element of"), sym("∪", "Union"), sym("∩", "Intersection"),
            sym("∪", "Union (Extra Math)", style: .extraMath), sym("∩", "Intersection (Extra Math)", style: .extraMath),
            sym("⊂", "Subset of"), sym("⊃", "Superset of"), sym("⊆", "Subset of or equal to"),
            sym("⊇", "Superset of or equal to"), sym("⊄", "Not a subset of"), sym("∅", "Empty set"),
        ])

    /// Verified 5 x 7 grid (Mac 5.x manual; same in MathType 7).
    static let miscellaneous = Palette(
        id: "miscellaneous", name: "Miscellaneous symbols", kind: .symbol, face: .row([.text("∂∞"), .italic("ℓ")]),
        columns: 5, gridConfidence: .verified, itemsConfidence: .verified,
        items: [
            sym("∂", "Partial differential", style: .symbol), sym("℘", "Weierstrass p", style: .symbol),
            sym("ℑ", "Imaginary part", style: .symbol), sym("ℜ", "Real part", style: .symbol),
            sym("ℵ", "Aleph", style: .symbol),
            sym("ℝ", "Real numbers", style: .extraMath), sym("ℤ", "Integers", style: .extraMath),
            sym("ℂ", "Complex numbers", style: .extraMath), sym("ℚ", "Rational numbers", style: .extraMath),
            sym("ℕ", "Natural numbers", style: .extraMath),
            sym("∞", "Infinity", style: .symbol), sym("ℏ", "h-bar", style: .extraMath),
            sym("ƛ", "Lambda-bar", style: .extraMath), sym("ℓ", "Script l", style: .extraMath),
            sym("†", "Dagger", style: .text),
            sym("∆", "Increment", style: .symbol), sym("∇", "Nabla", style: .symbol), sym("Ω", "Ohm", style: .symbol),
            sym("℧", "Mho", style: .extraMath), sym("◊", "Lozenge", style: .symbol),
            sym("∑", "Summation", style: .symbol), sym("∏", "Product", style: .symbol),
            sym("∐", "Coproduct", style: .extraMath), sym("∫", "Integral", style: .symbol),
            sym("°", "Degree", style: .symbol),
            sym("∠", "Angle", style: .symbol), sym("∡", "Measured angle", style: .extraMath),
            sym("∢", "Spherical angle", style: .extraMath), sym("⊥", "Perpendicular", style: .symbol),
            sym("∥", "Parallel to", style: .extraMath),
            sym("△", "Triangle", style: .extraMath), sym("□", "Square", style: .extraMath),
            sym("▭", "Rectangle", style: .extraMath), sym("▱", "Parallelogram", style: .extraMath),
            sym("○", "Circle", style: .extraMath),
        ])

    /// Keyboard order from MathType 7 (the 6.x grid order is Unknown).
    static let greekLower = Palette(
        id: "greekLower", name: "Greek characters (lowercase)", kind: .symbol, face: .text("λωθ"),
        columns: 7, gridConfidence: .unknown, itemsConfidence: .inferred,
        items: [
            greek("α", "Alpha"), greek("β", "Beta"), greek("χ", "Chi"), greek("δ", "Delta"),
            greek("ε", "Epsilon"), greek("φ", "Phi"), greek("ϕ", "Phi (variant)"), greek("γ", "Gamma"),
            greek("η", "Eta"), greek("ι", "Iota"), greek("κ", "Kappa"), greek("λ", "Lambda"),
            greek("μ", "Mu"), greek("ν", "Nu"), greek("ο", "Omicron"), greek("π", "Pi"),
            greek("ϖ", "Pi (variant)"), greek("θ", "Theta"), greek("ϑ", "Theta (variant)"), greek("ρ", "Rho"),
            greek("σ", "Sigma"), greek("ς", "Final sigma"), greek("τ", "Tau"), greek("υ", "Upsilon"),
            greek("ω", "Omega"), greek("ξ", "Xi"), greek("ψ", "Psi"), greek("ζ", "Zeta"),
        ])

    static let greekUpper = Palette(
        id: "greekUpper", name: "Greek characters (uppercase)", kind: .symbol, face: .text("ΛΩΘ"),
        columns: 6, gridConfidence: .unknown, itemsConfidence: .inferred,
        items: [
            greek("Α", "Alpha"), greek("Β", "Beta"), greek("Χ", "Chi"), greek("Δ", "Delta"),
            greek("Ε", "Epsilon"), greek("Φ", "Phi"), greek("Γ", "Gamma"), greek("Η", "Eta"),
            greek("Ι", "Iota"), greek("Κ", "Kappa"), greek("Λ", "Lambda"), greek("Μ", "Mu"),
            greek("Ν", "Nu"), greek("Ο", "Omicron"), greek("Π", "Pi"), greek("Θ", "Theta"),
            greek("Ρ", "Rho"), greek("Σ", "Sigma"), greek("Τ", "Tau"), greek("ϒ", "Upsilon (hook)"),
            greek("Ω", "Omega"), greek("Ξ", "Xi"), greek("Ψ", "Psi"), greek("Ζ", "Zeta"),
        ])
}
