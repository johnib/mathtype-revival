// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// A stable error code (#310): the raw value is for queries (snake_case), `number` is the
/// short reference a user can quote (MTR-###, the first digit is the area). Both are frozen:
/// a code is never renumbered or reused. No case carries a value, so a code never holds user
/// content.
public enum DiagCode: String, CaseIterable, Sendable, DiagToken {
    // 1xx permission and input
    case noAccessibilityPermission = "no_accessibility_permission"
    case hotKeyRegistration = "hot_key_registration"
    case eventTapUnavailable = "event_tap_unavailable"
    case eventCreation = "event_creation"
    // 2xx Pages state
    case pagesNotRunning = "pages_not_running"
    case pagesNotFrontmost = "pages_not_frontmost"
    case noPagesWindow = "no_pages_window"
    case pagesShowsDialog = "pages_shows_dialog"
    case pasteboardWrite = "pasteboard_write"
    case noTextCaret = "no_text_caret"
    // 3xx keys and selection
    case keysNotHandled = "keys_not_handled"
    case noCopyAnswer = "no_copy_answer"
    case selectionChanged = "selection_changed"
    case selectionNotOnlyEquation = "selection_not_only_equation"
    case pagesLostFront = "pages_lost_front"
    case pagesLostFrontPasted = "pages_lost_front_pasted"
    case clipboardChanged = "clipboard_changed"
    case mouseUsed = "mouse_used"
    case clipboardNotHere = "clipboard_not_here"
    // 4xx insert
    case insertNotConfirmed = "insert_not_confirmed"
    case pagesShowedDialogDuringInsert = "pages_showed_dialog_during_insert"
    case insertedButNotFinished = "inserted_but_not_finished"
    case equationNotFound = "equation_not_found"
    // 5xx Accessibility
    case axCall = "ax_call"
    case axTimeout = "ax_timeout"
    case axElementNotFound = "ax_element_not_found"
    case valueMismatch = "value_mismatch"
    // 6xx native Pages equation
    case unsupportedInPagesEquation = "unsupported_in_pages_equation"
    case equationTextNotTaken = "equation_text_not_taken"
    // 7xx editor
    case pdfBuildFailed = "pdf_build_failed"
    case payloadDecodeFailed = "payload_decode_failed"
    // 8xx launch
    case fontCheckTimeout = "font_check_timeout"
    // 9xx
    case unknown

    public var number: Int {
        switch self {
        case .noAccessibilityPermission: 101
        case .hotKeyRegistration: 102
        case .eventTapUnavailable: 103
        case .eventCreation: 104
        case .pagesNotRunning: 201
        case .pagesNotFrontmost: 202
        case .noPagesWindow: 203
        case .pagesShowsDialog: 204
        case .pasteboardWrite: 205
        case .noTextCaret: 206
        case .keysNotHandled: 301
        case .noCopyAnswer: 302
        case .selectionChanged: 303
        case .selectionNotOnlyEquation: 304
        case .pagesLostFront: 305
        case .pagesLostFrontPasted: 306
        case .clipboardChanged: 307
        case .mouseUsed: 308
        case .clipboardNotHere: 309
        case .insertNotConfirmed: 401
        case .pagesShowedDialogDuringInsert: 402
        case .insertedButNotFinished: 403
        case .equationNotFound: 404
        case .axCall: 501
        case .axTimeout: 502
        case .axElementNotFound: 503
        case .valueMismatch: 504
        case .unsupportedInPagesEquation: 601
        case .equationTextNotTaken: 602
        case .pdfBuildFailed: 701
        case .payloadDecodeFailed: 702
        case .fontCheckTimeout: 801
        case .unknown: 901
        }
    }

    /// "MTR-301".
    public var reference: String { "MTR-\(number)" }
}

/// How a flow ended, for counting and grouping (#310).
public enum FlowOutcome: String, CaseIterable, Sendable, DiagToken {
    case ok
    /// Not started: a state the user has to change first (permission, Pages, a dialog).
    case refused
    /// Stopped before the paste: the equation is not in.
    case nothingInserted = "nothing_inserted"
    /// The paste went out; whether it is in is not known.
    case resultUnknown = "result_unknown"
    /// In the document, but a later step (the baseline) did not finish.
    case insertedNotFinished = "inserted_not_finished"
    case cancelled
}
