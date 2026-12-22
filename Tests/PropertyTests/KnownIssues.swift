// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// Property failures with an open issue. Remove an entry (and its repro's `withKnownIssue`)
/// when the issue is fixed.
enum KnownIssues {
    static let latex: [KnownFailure] = []
    static let mathML: [KnownFailure] = []
    static let editor: [KnownEditorFailure] = []

    /// An op that would trap on this state, so the run stops before it (none open).
    static func editorCrash(before op: EditorOp, in s: EditorState) -> String? { nil }

    /// Equations that trap in layout, so the layout and PDF properties do not run them (none open).
    static let layoutCrashes: [KnownCrash] = []
}

struct KnownEditorFailure: Sendable {
    var issue: String
    var matches: @Sendable (_ run: EditorRun, _ failure: String) -> Bool
}
