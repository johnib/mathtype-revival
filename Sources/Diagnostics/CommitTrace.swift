// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

// The commit's and the removal's trace (#320): closed tokens and counts only, never the
// clipboard, a key or any text.

/// Close and Return, or File > Update.
public enum CommitKind: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case close, update
}

/// What the commit replaces in Pages (`PagesHost.Target`).
public enum CommitTarget: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case caret, selection, object
    case lastInsert = "last_insert"
}

/// How the Baseline Shift was set: Format > Font > Baseline, the More Text Options popover,
/// or not at all.
public enum BaselinePath: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case menu, popover, none
}

/// The language Pages shows its menus in: the app finds them by their English titles.
public enum PagesUILanguage: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case english = "en"
    case other
}

/// A menu that the app looks up by its English title (#320).
public enum MenuLookup: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    /// Edit > Copy (the selection state).
    case editCopy = "edit_copy"
    /// Format > Font > Baseline (the Baseline Shift by menu).
    case formatBaseline = "format_baseline"
}

public extension Flow {
    /// An English menu title was not found (a Pages in another language): recorded on the
    /// current span and in the log, so a wait that ran to its timeout has a reason.
    static func menuLookupFailed(_ menu: MenuLookup) {
        current?.set(.menuLookupFailed, .token(menu))
        Diag.log(.ax, .notice, "menu not found by its English title", fields: ["menu": .token(menu)])
    }
}
