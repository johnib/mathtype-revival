// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

// The open's trace (#319): how the editor was opened, what it opened, why an open was refused.
// Closed tokens only: never a document name, a selection's text or a key.

/// What an open did.
public enum OpenMode: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    /// An empty editor: no equation was selected, or the open came from the menu bar.
    case new
    /// The selected equation was read: the editor edits it.
    case editAgain = "edit_again"
    /// Pages did not answer the read (busy): a new equation, inserted after any selection.
    case selectionUnreadable = "selection_unreadable"
    /// The editor was parked after a failed close (#75), and came back.
    case resumeParked = "resume_parked"
    /// The editor was open already: it came to the front.
    case alreadyOpen = "already_open"
}

/// Why an open was refused (`mtr.outcome=refused`).
public enum OpenRefusedReason: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    /// No Accessibility permission.
    case noAX = "no_ax"
    /// Cmd+E came while another app than Pages was in front.
    case notPages = "not_pages"
    /// The selection had text besides the equation.
    case selectionHasText = "selection_has_text"
    /// The clipboard is from another device and not on this Mac yet: no look at the selection.
    case clipboardNotHere = "clipboard_not_here"
    /// An edit-again read was still running: the second Cmd+E was ignored.
    case busy
}

/// What the edit-again read found in Pages.
public enum SelectionState: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    /// A caret: nothing selected.
    case none
    /// Our picture, selected as an object (a click on it).
    case object
    /// Our picture, selected as text.
    case text
    /// Pages did not answer (busy).
    case unknownBusy = "unknown_busy"
    /// Text besides the equation.
    case mixed
    /// The read failed.
    case error
}

/// Which Pages: the App Store app, or the Creator Studio one.
public enum PagesVariant: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case pages
    case creatorStudio = "creator_studio"
}

public extension Span {
    /// The open's start attributes: where it came from and whether the app was active.
    func setOpen(source: OpenSource, appActive: Bool) {
        set(.openSource, .token(source))
        set(.appActive, .bool(appActive))
    }

    /// The Pages the open came from: its version (numbers only) and variant.
    func setPages(version: AppVersion?, variant: PagesVariant) {
        if let version { set(.pagesVersion, .version(version)) }
        set(.pagesVariant, .token(variant))
    }

    /// Ends the open as refused, with its reason.
    func refuseOpen(_ reason: OpenRefusedReason, error: DiagCode? = nil) {
        set(.openRefusedReason, .token(reason))
        end(outcome: .refused, error: error)
    }

    /// Where the time of an open went: the reads of Pages and any wait for an earlier commit (until
    /// the app starts to make the editor window), the window itself, and the wait for the keyboard. `window` and `shown` are times since the start.
    func setOpenParts(window: Duration?, shown: Duration?, total: Duration) {
        guard let window else { return }
        // The keyboard can come while the window is being shown: then there was no wait for it.
        let shown = min(shown ?? total, total)
        func ms(_ d: Duration) -> TelemetryValue { .int(max(0, Int((d / .milliseconds(1)).rounded()))) }
        set(.openReadMs, ms(window))
        set(.openWindowMs, ms(shown - window))
        set(.openKeyboardMs, ms(total - shown))
    }

    /// Ends the open when the editor window is key: the keys typed during it, as a capped count.
    func endOpen(keysReplayed: Int) {
        set(.openKeysReplayed, .int(Telemetry.count(keysReplayed)))
        end()
    }
}
