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
    case menu, popover, native, none
}

/// The language Pages shows its menus in: the app finds them by their English titles.
public enum PagesUILanguage: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case english = "en"
    case other
}

/// What macOS lets the app do with Pages (#665).
public enum PagesAccess: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case granted
    /// The app may control another app, but not Pages (macOS 27.3 and later).
    case notForPages = "not_for_pages"
    case off
}

/// A menu that the app looks up by its English title (#320).
public enum MenuLookup: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    /// Edit > Copy (the selection state).
    case editCopy = "edit_copy"
    /// Format > Font > Baseline (the Baseline Shift by menu).
    case formatBaseline = "format_baseline"
}

/// How the app saw a click: from macOS as an event, or only that a button is down (it can be in any window).
public enum MouseSource: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case eventTap = "event_tap"
    case buttonState = "button_state"
}

/// Where a read of the selection (Edit > Copy in Pages' menus) got no answer (#665).
public enum MenuReadStage: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case menuBar = "menu_bar"
    case titles
    case editMenu = "edit_menu"
    case copyItem = "copy_item"
    case enabledState = "enabled_state"
}

public extension Flow {
    /// A read of the selection got no answer: the last one, how many in a row, and the longest of them. "Refused at
    /// once" and "Pages is slow" look the same to the user (#665). `axError` 0: an answer, but not a usable one.
    static func selectionReadFailed(_ stage: MenuReadStage, axError: Int, inARow: Int, longestMs: Int) {
        current?.set(.selectionReadStage, .token(stage))
        current?.set(.selectionReadError, .int(axError))
        current?.set(.selectionReadFailures, .int(inARow))
        current?.set(.selectionReadMaxMs, .int(longestMs))
        if inARow == 1 {
            Diag.log(.ax, .notice, "the selection could not be read (AXError \(axError))", fields: ["stage": .token(stage)])
        }
    }

    /// An English menu title was not found (a Pages in another language): recorded on the
    /// current span and in the log, so a wait that ran to its timeout has a reason.
    static func menuLookupFailed(_ menu: MenuLookup) {
        current?.set(.menuLookupFailed, .token(menu))
        Diag.log(.ax, .notice, "menu not found by its English title", fields: ["menu": .token(menu)])
    }
}
