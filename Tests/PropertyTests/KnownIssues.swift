import MathCore

/// Property failures with an open issue. Remove an entry (and its repro's `withKnownIssue`)
/// when the issue is fixed.
enum KnownIssues {
    /// Vector-Matrix runs join tokens with no space: `\mathbf{\alphax}`.
    static let latex: [KnownFailure] = [
        KnownFailure(issue: "#105") { _, f in f.hasPrefix("unknown control word") && f.contains("\\mathbf{") },
    ]
    static let mathML: [KnownFailure] = []
    static let editor: [KnownEditorFailure] = [
        KnownEditorFailure(issue: "#106") { _, f in f.hasPrefix("known crash #106") },
    ]

    /// An op that would trap on this state, so the run stops before it.
    static func editorCrash(before op: EditorOp, in s: EditorState) -> String? {
        // Size > a size role on a selection holding a pile of more than 2 lines indexes
        // past `slotSizes(in:)` (StyleEditing.swift, applySize).
        if case .size(.role) = op, let r = s.selection,
           s.currentSlot.items[r].contains(where: { $0.template.map { $0.kind == .pile && $0.slots.count > 2 } ?? false }) {
            return "known crash #106: Size role on a selected pile of more than 2 lines (not run)"
        }
        return nil
    }

    /// Space glyphs have no ink (CGRect.null): a slot of only spaces, or a space as a
    /// script base, gives infinite layout sizes, and a radical or fence around it traps
    /// in GlyphConstruction (Int(inf)).
    static let whitespaceSlot = KnownCrash(issue: "#104") { $0.hasInklessSpace }
    static let layoutCrashes: [KnownCrash] = [whitespaceSlot]
}

extension Equation {
    /// A slot of only spaces, or a space as the base of a script: space glyphs have no ink.
    var hasInklessSpace: Bool {
        func space(_ i: Item?) -> Bool { i?.char?.scalar.properties.isWhitespace == true }
        func bad(_ s: Slot) -> Bool {
            if !s.items.isEmpty, s.items.allSatisfy(space) { return true }
            for (i, item) in s.items.enumerated() {
                guard let t = item.template else { continue }
                if t.kind.isScript, i > 0, space(s.items[i - 1]) { return true }
                if t.kind.isLeftScript, i + 1 < s.items.count, space(s.items[i + 1]) { return true }
                if t.slots.contains(where: bad) { return true }
            }
            return false
        }
        return bad(root)
    }
}

struct KnownEditorFailure: Sendable {
    var issue: String
    var matches: @Sendable (_ run: EditorRun, _ failure: String) -> Bool
}
