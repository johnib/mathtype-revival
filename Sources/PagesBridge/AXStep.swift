// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics

/// The Pages UI element or wait an Accessibility step was for (#310): a closed set, so errors
/// group by step and never carry free text. `label` is the English the error description
/// has always used.
public enum AXStep: String, CaseIterable, Sendable, DiagToken {
    // The Format inspector and its Baseline Shift field (BaselineShifter).
    case pagesWindow = "pages_window"
    case formatInspector = "format_inspector"
    case formatToolbarButton = "format_toolbar_button"
    case formatInspectorMenu = "format_inspector_menu"
    case formatTextTab = "format_text_tab"
    case textTab = "text_tab"
    case styleSubTab = "style_sub_tab"
    case moreTextOptionsButton = "more_text_options_button"
    case moreTextOptionsPopover = "more_text_options_popover"
    case popover
    case latePopover = "late_popover"
    case popoverClose = "popover_close"
    case gearClose = "gear_close"
    case baselineShiftField = "baseline_shift_field"
    case baselineShift = "baseline_shift"
    case baselineShiftFocus = "baseline_shift_focus"
    case baselineShiftValue = "baseline_shift_value"
    case inspectorScroll = "inspector_scroll"
    // Format > Font > Baseline (the menu path).
    case baselineMenu = "baseline_menu"
    case baselineUseDefault = "baseline_use_default"
    case baselineRaise = "baseline_raise"
    case baselineLower = "baseline_lower"
    // The commit's keys.
    case zeroWidthSpaceSelect = "zero_width_space_select"
    // Pages' equation dialog (the native insert).
    case equationDialog = "equation_dialog"
    case equationDialogClose = "equation_dialog_close"
    case insertEquationDialog = "insert_equation_dialog"
    case closedEquationDialog = "closed_equation_dialog"
    case insertEquationMenu = "insert_equation_menu"
    case insertButton = "insert_button"
    case insertButtonEnabled = "insert_button_enabled"
    case cancelButton = "cancel_button"
    case equationText = "equation_text"
    case equationTextFocus = "equation_text_focus"

    public var label: String {
        switch self {
        case .pagesWindow: "Pages window"
        case .formatInspector: "Format inspector (toolbar or View > Inspector > Format)"
        case .formatToolbarButton: "toolbar Format"
        case .formatInspectorMenu: "View > Inspector > Format"
        case .formatTextTab: "Format > Text tab"
        case .textTab: "Text tab"
        case .styleSubTab: "Style sub-tab"
        case .moreTextOptionsButton: "More Text Options button"
        case .moreTextOptionsPopover: "More Text Options popover"
        case .popover: "popover"
        case .latePopover: "late popover"
        case .popoverClose: "popover to close"
        case .gearClose: "gear (close)"
        case .baselineShiftField: "Baseline Shift field"
        case .baselineShift: "Baseline Shift"
        case .baselineShiftFocus: "Baseline Shift focus"
        case .baselineShiftValue: "Baseline Shift value"
        case .inspectorScroll: "inspector scroll to top"
        case .baselineMenu: "Format > Font > Baseline"
        case .baselineUseDefault: "Format > Font > Baseline > Use Default"
        case .baselineRaise: "Format > Font > Baseline > Raise"
        case .baselineLower: "Format > Font > Baseline > Lower"
        case .zeroWidthSpaceSelect: "Pages to select the U+200B (Shift+Right)"
        case .equationDialog: "equation dialog"
        case .equationDialogClose: "equation dialog to close"
        case .insertEquationDialog: "Insert > Equation dialog"
        case .closedEquationDialog: "a closed equation dialog (Pages may not accept this LaTeX)"
        case .insertEquationMenu: "Insert > Equation\u{2026}" // PagesEquationDialog.equationMenuTitle
        case .insertButton: "Insert"
        case .insertButtonEnabled: "Insert button enabled"
        case .cancelButton: "Cancel"
        case .equationText: "equation text"
        case .equationTextFocus: "equation text focus"
        }
    }
}

/// The Accessibility actions we perform.
public enum AXAction: String, Sendable {
    case press = "AXPress", cancel = "AXCancel", confirm = "AXConfirm"
}

/// The Accessibility attributes we set.
public enum AXSettable: String, Sendable {
    case focused = "AXFocused", value = "AXValue"
}

/// The call that failed: an action, or setting an attribute.
public enum AXCall: Equatable, Sendable {
    case perform(AXAction)
    case set(AXSettable)

    var text: String {
        switch self {
        case .perform(let a): a.rawValue
        case .set(let s): "set \(s.rawValue)"
        }
    }
}

/// The step at which a commit stopped after the picture went in (#310).
public enum FinishStage: String, Sendable, DiagToken {
    /// The picture's Baseline Shift.
    case baseline
    /// The keys after the shift (the caret after the picture).
    case lastStep = "last_step"
    /// The reset of the U+200B's shift.
    case zeroWidthSpaceShift = "zero_width_space_shift"
}

extension AXStep: TelemetryToken {}
extension FinishStage: TelemetryToken {}
