// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
import MathCore

/// One editor action: a command, or a menu / clipboard call on `EditorState`.
enum EditorOp: Equatable, CustomStringConvertible {
    case command(EditCommand)
    case undo, redo, cut, paste([Item]), pasteClipboard, selectAll
    case style(StyleChoice), size(SizeChoice), stepSize(Int), resetSizeSteps
    case click(Int, Int) // slot number in Tab order, gap index
    case drag(Int, Int, Int, Int) // the same two times
    case vertical(up: Bool, index: Int)

    var description: String {
        switch self {
        case .command(let c): ".command(.\(c))"
        case .paste(let items): ".paste(\(Equation(root: Slot(items: items)).json))"
        case .click(let s, let i): ".click(slot: \(s), index: \(i))"
        case .drag(let s, let i, let t, let j): ".drag(\(s), \(i), \(t), \(j))"
        case .undo: ".undo"
        case .redo: ".redo"
        case .cut: ".cut"
        case .pasteClipboard: ".pasteClipboard"
        case .selectAll: ".selectAll"
        case .style(let c): ".style(\(c))"
        case .size(let c): ".size(\(c))"
        case .stepSize(let d): ".stepSize(\(d))"
        case .resetSizeSteps: ".resetSizeSteps"
        case .vertical(let up, let i): ".vertical(up: \(up), index: \(i))"
        }
    }

    static func random(_ rng: inout SeededRNG, gen: EquationGenerator) -> EditorOp {
        switch rng.int(0...33) {
        case 0...4: return .command(.insert(rng.pick(EquationGenerator.scalars)))
        case 5: return .command(.insertChar(gen.char(&rng)))
        case 6, 7: return .command(.insertTemplate(gen.kind(&rng)))
        case 8: return .command(rng.chance(0.7) ? .deleteBackward : .deleteForward)
        case 9: return .command(rng.pick([.moveLeft, .moveRight, .moveHome, .moveEnd, .moveUp, .moveDown]))
        case 10: return .command(rng.chance(0.5) ? .nextSlot : .previousSlot)
        case 11: return .command(rng.chance(0.5) ? .selectLeft : .selectRight)
        case 12: return .command(.newLine)
        case 13: return .command(rng.chance(0.8) ? .embellish(rng.pick(Embellishment.allCases)) : .removeEmbellishments)
        case 14: return .command(.matrix(rng.pick(MatrixEdit.allCases)))
        case 15: return .command(.resizeMatrix(rows: rng.int(0...5), columns: rng.int(0...5)))
        case 16:
            switch rng.int(0...2) {
            case 0:
                switch rng.int(0...5) {
                case 0: return .command(.nudge(dx: 0.5, dy: -0.5))
                case 1: return .command(.resetNudge)
                case 2: return .command(.setLineSpacing(rng.chance(0.5) ? nil : 200))
                case 3: return .command(.rotateFenceAlignment)
                case 4: return .command(.setInline(rng.chance(0.5)))
                default: return .command(.verticalAlign(rng.pick(VAlignment.allCases)))
                }
            case 1: return .command(.setRowAlignment(rng.pick(RowAlignment.allCases)))
            default: return .command(.align(rng.pick(HAlignment.allCases)))
            }
        case 17, 18: return .undo
        case 19: return .redo
        case 20: return .cut
        case 21:
            var small = gen
            small.maxDepth = 2
            return rng.chance(0.5) ? .pasteClipboard : .paste(small.slot(size: .full, depth: 0, &rng).items)
        case 22: return .selectAll
        case 23:
            return .style(rng.pick([.math, .greek, .style(rng.pick(Style.allCases)),
                                    .other(FontChoice(family: rng.pick(EquationGenerator.fontFamilies)))]))
        case 24: return .size(rng.chance(0.8) ? .role(rng.pick(SizeRole.allCases)) : .other(rng.pick(EquationGenerator.pointSizes)))
        case 25: return rng.chance(0.8) ? .stepSize(rng.chance(0.5) ? 1 : -1) : .resetSizeSteps
        case 30, 31: return .drag(rng.int(0...40), rng.int(-1...6), rng.int(0...40), rng.int(-1...6))
        case 32, 33:
            return .command(rng.pick([.selectUp, .selectDown, .selectHome, .selectEnd, .selectSlot, .skipLeft, .skipRight,
                                      .moveWordLeft, .moveWordRight, .selectWordLeft, .selectWordRight,
                                      .deleteWordBackward, .deleteWordForward, .deleteToSlotStart]))
        case 26, 27: return .click(rng.int(0...40), rng.int(-1...6))
        default: return .vertical(up: rng.chance(0.5), index: rng.int(-1...6))
        }
    }
}

/// Runs ops on an editor and checks the invariants after each; returns the first problem.
struct EditorRun {
    var initial: Equation
    var ops: [EditorOp]

    static func generate(seed: UInt64) -> EditorRun {
        var rng = SeededRNG(seed: seed)
        var gen = EquationGenerator()
        gen.maxDepth = 3
        let initial = rng.chance(0.5) ? Equation() : Equation(root: gen.slot(size: .full, depth: 0, &rng))
        let ops = (0..<rng.int(10...60)).map { _ in EditorOp.random(&rng, gen: gen) }
        return EditorRun(initial: initial, ops: ops)
    }

    func check() -> String? {
        var s = EditorState(equation: initial)
        var clipboard: [Item] = []
        if let p = Self.problem(s) { return "initial state: \(p)" }
        let trace = Debug.traceOps
        if trace { Debug.log("initial \(initial.json)") }
        for (n, op) in ops.enumerated() {
            if let crash = KnownIssues.editorCrash(before: op, in: s) { return crash }
            if trace { Debug.log("op \(n) \(op) cursor \(s.cursor) anchor \(String(describing: s.anchor)) eq \(s.equation.json)") }
            switch op {
            case .command(let c): s.apply(c)
            case .undo: s.undo()
            case .redo: s.redo()
            case .cut: if let items = s.cutSelection() { clipboard = items }
            case .paste(let items): s.insert(items: items)
            case .pasteClipboard: s.insert(items: clipboard)
            case .selectAll: s.selectAll()
            case .style(let c): s.applyStyle(c)
            case .size(let c): s.applySize(c)
            case .stepSize(let d): s.stepSize(by: d)
            case .resetSizeSteps: s.resetSizeSteps()
            case .click(let k, let i):
                let paths = s.equation.slotPaths
                s.setCursor(Cursor(path: paths[k % paths.count], index: i))
            case .drag(let k, let i, let l, let j):
                let paths = s.equation.slotPaths
                s.select(from: Cursor(path: paths[k % paths.count], index: i), to: Cursor(path: paths[l % paths.count], index: j))
            case .vertical(let up, let i): s.moveVertically(up: up) { _ in i }
            }
            if let p = Self.problem(s) { return "after op \(n) \(op): \(p)" }
        }
        // Undo all goes back to the initial equation; redo all comes back to the newest edit.
        while s.redo() {
            if let p = Self.problem(s) { return "after redo: \(p)" }
        }
        let last = s.equation
        var undos = 0
        while s.undo() {
            undos += 1
            if let p = Self.problem(s) { return "after undo \(undos): \(p)" }
            if undos > ops.count + 1 { return "more undo steps (\(undos)) than ops" }
        }
        if s.equation != initial { return "undo all gives \(s.equation.json), not the initial \(initial.json)" }
        while s.redo() {
            if let p = Self.problem(s) { return "after redo: \(p)" }
        }
        if s.equation != last { return "redo all gives \(s.equation.json), not \(last.json)" }
        return nil
    }

    /// Cursor, selection and template shapes must stay valid.
    static func problem(_ s: EditorState) -> String? {
        guard let slot = s.equation.slot(at: s.cursor.path) else { return "cursor path \(s.cursor.path.steps) does not exist" }
        if !(0...slot.items.count).contains(s.cursor.index) { return "cursor index \(s.cursor.index) outside 0...\(slot.items.count)" }
        if s.selection == nil, s.cursor.path.parent != nil, slot.items.count == 1, slot.items[0].template?.kind == .pile {
            return "the insertion point is beside the lines of the slot \(s.cursor.path.steps)" // #561
        }
        if let a = s.anchor, !(0...slot.items.count).contains(a) { return "anchor \(a) outside 0...\(slot.items.count)" }
        for t in s.equation.allTemplates {
            if !t.kind.accepts(slotCount: t.slots.count) { return "\(t.kind) has \(t.slots.count) slots" }
            if case .matrix(_, let c) = t.kind, !t.alignments.isEmpty, t.alignments.count != c {
                return "matrix with \(c) columns has \(t.alignments.count) alignments"
            }
            if case .matrix(let r, _) = t.kind, !t.rowAlignments.isEmpty, t.rowAlignments.count != r {
                return "matrix with \(r) rows has \(t.rowAlignments.count) row alignments"
            }
            if case .matrix(let r, let c) = t.kind, (!t.rowLines.isEmpty && t.rowLines.count != r - 1)
                || (!t.columnLines.isEmpty && t.columnLines.count != c - 1) {
                return "matrix \(r) x \(c) has \(t.rowLines.count) row lines and \(t.columnLines.count) column lines"
            }
        }
        return nil
    }

    /// Smaller runs: fewer ops (chunks, then one at a time), a simpler initial equation.
    func shrunk(_ fails: (EditorRun) -> Bool) -> EditorRun {
        var cur = self
        var progress = true
        var budget = 3000
        while progress, budget > 0 {
            progress = false
            var cands: [EditorRun] = []
            var size = max(1, cur.ops.count / 2)
            while size >= 1 {
                var start = 0
                while start < cur.ops.count {
                    var o = cur.ops
                    o.removeSubrange(start..<min(start + size, o.count))
                    cands.append(EditorRun(initial: cur.initial, ops: o))
                    start += size
                }
                size /= 2
            }
            cands += Shrink.candidates(cur.initial).map { EditorRun(initial: $0, ops: cur.ops) }
            for c in cands {
                budget -= 1
                if fails(c) { cur = c; progress = true; break }
                if budget <= 0 { break }
            }
        }
        return cur
    }

    var repro: String {
        "initial: \(initial.json)\nops: [\(ops.map(\.description).joined(separator: ", "))]"
    }
}

/// Property 4: random command sequences never crash, keep the cursor valid,
/// and undo all gives back the initial equation.
@Test(arguments: Seeds.chunks)
func editorCommandSequences(chunk: Int) {
    var reported = 0
    for seed in Seeds.chunk(chunk, of: Seeds.chunks.count) where Debug.seed == nil || Debug.seed == seed {
        let run = EditorRun.generate(seed: seed)
        if Debug.traceSeeds { Debug.log("editor seed \(seed)") }
        guard let failure = run.check() else { continue }
        let minimal = reported < 3 ? run.shrunk { $0.check() != nil } : run
        reported += 1
        let message = "editor run failed, seed \(seed): \(minimal.check() ?? failure)\n\(minimal.repro)"
        if let k = KnownIssues.editor.first(where: { $0.matches(minimal, minimal.check() ?? failure) }) {
            withKnownIssue("\(k.issue): editor", isIntermittent: true) { Issue.record(Comment(rawValue: message)) }
        } else {
            Issue.record(Comment(rawValue: message))
        }
    }
}
