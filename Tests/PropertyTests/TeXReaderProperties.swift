// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
import MathCore
@testable import MathExport

/// The equation without the differences that are not in its LaTeX: two characters with the same command,
/// zero spaces, styles that LaTeX has no command for, a ∑ whose scripts are not its limits.
private func canonical(_ slot: Slot) -> Slot {
    var s = slot
    s.items = []
    for item in slot.items {
        switch item {
        case .char(var c):
            if c.scalar == MathSpace.zero { continue }
            if c.scalar == "~" { c.scalar = "\u{223C}" } // \sim
            if c.scalar == "\u{3BF}" { c.scalar = "o" }
            if c.scalar == "'" { c.scalar = "\u{2032}" }
            // The letters "sin" of the Variable style are "sin" in LaTeX; the reader makes the function.
            if c.style != .text, c.style != .vectorMatrix, c.style != .function { c.style = nil }
            if c.scalar == "\u{00B0}", let last = s.items.last, isOperator(last) { s.items.append(.char(Char("x"))) }
            // The end of an operand is not in LaTeX: \sum\text{a}\text{b} is \sum\text{ab} the second time.
            if c.style != nil, case .bigOperator? = s.items.last?.template?.kind { s.items.append(.char(Char("x"))) }
            s.items.append(.char(c))
        case .template(var t):
            t.slots = t.slots.map(canonical)
            switch t.kind {
            // What ends the operand is not in LaTeX, and \hat{=} is a mark or a template: no place where
            // Align At = or . splits the line there.
            case .bigOperator: t.slots[0] = withoutSplits(t.slots[0])
            case .bar, .accent, .limit: t.slots = t.slots.map(withoutSplits)
            default: break
            }
            // An operator with one limit, or a left script, and then a script: for TeX two scripts of one thing.
            if t.kind.isScript, let last = s.items.last {
                let joins = switch last.template?.kind {
                case .largeOperator?, .bigOperator?, .leftSuperscript?, .leftSubscript?, .leftSubSuperscript?: true
                default: isOperator(last)
                }
                if joins { s.items.append(.char(Char("x"))) }
            }
            s.items.append(.template(t))
        }
    }
    return s
}

private func isOperator(_ item: Item) -> Bool {
    switch item {
    case .char(let c): c.embellishments.isEmpty && c.style == nil && BigOperator.allCases.contains { $0.scalar == c.scalar }
    case .template(let t): if case .bigOperator(_, .none) = t.kind { t.slots[0].isEmpty } else { false }
    }
}

private func withoutSplits(_ slot: Slot) -> Slot {
    var s = slot
    s.items = slot.items.map {
        guard case .char(var c) = $0, c.scalar == "." || AutoStyle.mathClass(for: c.scalar) == .relation else { return $0 }
        c.scalar = "x"
        return .char(c)
    }
    return s
}

/// The tokens without the \mathbin{}, \mathrel{} and \mathop{} around a colored character: a strike is a mark on the
/// character or a template around it, with the same LaTeX, and only the first has the spacing.
private func tokens(_ latex: String) -> [TeXReader.Token] {
    let t = TeXReader.tokenize(latex)
    var out: [TeXReader.Token] = []
    var closes: [Bool] = [] // for each open brace: its closing one stays
    var i = 0
    while i < t.count {
        if t[i] == .command("mathbin") || t[i] == .command("mathrel") || t[i] == .command("mathop"),
           t[(i + 1)...].starts(with: TeXReader.tokenize("{{\\color")) {
            closes.append(false)
            i += 2
            continue
        }
        if t[i] == .char("{") { closes.append(true) }
        if t[i] == .char("}"), closes.popLast() == false { i += 1; continue }
        out.append(t[i])
        i += 1
    }
    return out
}

/// `slot` with an alignment mark at any place in some of its lines with Align At = (#542).
private func withMarks(_ slot: Slot, _ rng: inout SeededRNG) -> Slot {
    var s = slot
    for i in s.items.indices {
        guard case .template(var t) = s.items[i] else { continue }
        t.slots = t.slots.map { withMarks($0, &rng) }
        var columns: Int?
        if case .pile = t.kind { columns = 1 } else if case .matrix(_, let c) = t.kind { columns = c }
        if let columns {
            if t.alignments.isEmpty, rng.chance(0.5) { t.alignments = Array(repeating: .equals, count: columns) }
            for k in t.slots.indices where t.alignment(column: k % columns) == .equals && rng.chance(0.5) {
                t.slots[k].items.insert(.char(Char(Slot.alignmentMark)), at: rng.int(0...t.slots[k].items.count))
            }
        }
        s.items[i] = .template(t)
    }
    return s
}

/// #514: TeX entry reads all that Copy as LaTeX writes: the LaTeX of a random equation, read and written
/// again, is the same LaTeX (spaces between tokens aside). So nothing that is in the LaTeX is lost, and no
/// command goes in as its text.
@Test(arguments: Seeds.chunks)
func texEntryReadsWhatCopyAsLaTeXWrites(chunk: Int) {
    checkProperty("TeX entry", seeds: Seeds.chunk(chunk, of: Seeds.chunks.count)) { eq in
        let written = LaTeXWriter.latex(Equation(root: canonical(eq.root)))
        if let p = TeXReader.problem(in: written) { return "\(p) in \(written)" }
        let again = LaTeXWriter.latex(Equation(root: Slot(items: TeXReader.items(written) ?? [])))
        return tokens(again) == tokens(written) ? nil : "\(written)\n   read as: \(again)"
    }
}

/// #542: so does a line that is aligned at another place than its relation sign.
@Test(arguments: Seeds.chunks)
func texEntryReadsTheAlignmentMarks(chunk: Int) {
    checkProperty("Alignment marks", seeds: Seeds.chunk(chunk, of: Seeds.chunks.count)) { eq in
        var rng = SeededRNG(seed: UInt64(eq.json.utf8.count))
        let written = LaTeXWriter.latex(Equation(root: withMarks(canonical(eq.root), &rng)))
        if let p = TeXReader.problem(in: written) { return "\(p) in \(written)" }
        let again = LaTeXWriter.latex(Equation(root: Slot(items: TeXReader.items(written) ?? [])))
        return tokens(again) == tokens(written) ? nil : "\(written)\n   read as: \(again)"
    }
}
