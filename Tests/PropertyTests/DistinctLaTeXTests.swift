// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
import MathCore
@testable import MathExport

// #158: different palette items must not export to the same LaTeX: a reader of the LaTeX
// would get another template or symbol. Equal LaTeX is allowed only for the documented
// equivalents below (the same thing drawn the same way).

/// Every template kind with each parameter value, plus every box side combination.
private var kinds: [TemplateKind] {
    var k = TemplateKind.allCases
    for raw in 1...15 where !k.contains(.box(BoxSides(rawValue: raw))) { k.append(.box(BoxSides(rawValue: raw))) }
    return k
}

/// Slots get different letters, so a mapping that drops or swaps a slot shows.
private func sample(_ k: TemplateKind) -> Equation {
    let letters = Array("abcdefghij")
    let t = Template(k, (0..<k.slotCount).map { Slot(text: String(letters[$0 % letters.count])) })
    // A base on both sides: a script and a left script differ by the side they attach to.
    return Equation(root: Slot(items: [.char(Char("z")), .template(t), .char(Char("z"))]))
}

@Test func distinctTemplatesExportDistinctLaTeX() {
    var seen: [String: TemplateKind] = [:]
    for k in kinds {
        let out = LaTeXWriter.latex(sample(k))
        if let other = seen[out] {
            #expect(Bool(false), "\(other) and \(k) both export \(out)")
        } else {
            seen[out] = k
        }
    }
}

/// Characters that are the same symbol (or a Greek capital that looks like a Latin one).
private let equivalentSymbols: [Set<Unicode.Scalar>] = [
    ["\u{00B7}", "\u{22C5}"],   // middle dot, dot operator: \cdot
    ["~", "\u{223C}"],           // tilde, tilde operator: \sim
    ["\u{2206}", "\u{0394}"],    // increment, Greek capital delta: \Delta
    ["\u{03A9}", "\u{2126}"],    // Omega, ohm sign
    ["\u{03A5}", "\u{03D2}"],    // Upsilon, Upsilon with hook (no LaTeX command for the hook)
]

@Test func distinctSymbolsExportDistinctLaTeX() {
    var seen: [String: Unicode.Scalar] = [:]
    let scalars = Array(Set(LaTeXWriter.symbols.keys).union(LaTeXWriter.greek.keys)).sorted { $0.value < $1.value }
    for s in scalars {
        let out = LaTeXWriter.latex(Equation(root: Slot(items: [.char(Char(s))])))
        if let other = seen[out] {
            let ok = equivalentSymbols.contains { $0.contains(s) && $0.contains(other) }
                || out == String(Character(s)) // a raw character is itself
            #expect(ok, "U+\(String(other.value, radix: 16)) and U+\(String(s.value, radix: 16)) both export \(out)")
        } else {
            seen[out] = s
        }
    }
}

@Test func distinctEmbellishmentsExportDistinctLaTeX() {
    var seen: [String: Embellishment] = [:]
    for e in Embellishment.allCases {
        let out = LaTeXWriter.latex(Equation(root: Slot(items: [.char(Char("x", embellishments: [e]))])))
        if let other = seen[out] {
            #expect(Bool(false), "\(other) and \(e) both export \(out)")
        } else {
            seen[out] = e
        }
    }
}

