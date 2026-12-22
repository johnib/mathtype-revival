// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import ApplicationServices
import Diagnostics

/// What a sheet or a dialog of Pages is, for the message and the log (#480). A closed list: a title
/// that is not one of Pages' own can hold the name of a document, and stays out.
public enum PagesDialog: String, CaseIterable, Sendable, DiagToken {
    case templateChooser = "template_chooser"
    case openPanel = "open_panel"
    case savePanel = "save_panel"
    case welcome
    /// An alert: an error, or a question about the document. Pages asks one at the first change of a
    /// document that it cannot save.
    case message
    case other

    init(of window: some WindowElement) {
        if let panel = Self.filePanel(window) {
            self = panel
            return
        }
        self = switch window.string(kAXTitleAttribute) {
        case "Choose a Template": .templateChooser
        case "Welcome to Pages", "What\u{2019}s New in Pages": .welcome
        default: window.string(kAXDescriptionAttribute) == "alert" ? .message : .other
        }
    }

    /// AppKit's own identifiers.
    private static func filePanel(_ window: some WindowElement) -> PagesDialog? {
        switch window.string(kAXIdentifierAttribute) {
        case "open-panel": .openPanel
        case "save-panel": .savePanel
        default: nil
        }
    }

    /// For the alert of a commit that stopped. `pasted`: the equation can be in the document.
    func sentence(pasted: Bool) -> String? {
        switch self {
        case .templateChooser: "It is the template chooser."
        case .openPanel: "It is the Open dialog."
        case .savePanel: "It is the Save dialog."
        case .welcome: "It is the welcome window of Pages."
        case .message:
            "It is a message or a question from Pages. Read it there."
                + (pasted ? " Some answers take the equation out again." : "")
        case .other: nil
        }
    }

    /// The sheet or dialog that takes the keys of a commit. `.some(nil)`: none. nil: Pages does not
    /// answer.
    ///
    /// The keys go to the window with the keyboard. A document window has the subrole AXStandardWindow:
    /// only its own sheets count. The Open and Save dialogs of AppKit have that subrole too. AXDialog is
    /// each window with a title bar that cannot be the main window: a modal dialog, but also a panel.
    /// With the keyboard, both keep the keys from the text. A template chooser, a What's New window or a
    /// dialog without the keyboard does not count.
    static func find<W: WindowElement>(focused: W?, main: () -> W?) -> W?? {
        if let focused {
            // Pages' close sheet ("Do you want to keep this new document?") is the focused window
            // itself, role AXSheet (checked on screen, #180).
            if focused.role == "AXSheet" { return focused }
            let subrole = focused.string(kAXSubroleAttribute)
            if subrole == kAXDialogSubrole || subrole == kAXSystemDialogSubrole { return focused }
            if subrole == kAXStandardWindowSubrole { return filePanel(focused) == nil ? .some(sheet(on: focused)) : focused }
        }
        guard let window = main() ?? focused else { return nil }
        return .some(sheet(on: window))
    }

    private static func sheet<W: WindowElement>(on window: W) -> W? { window.children.first { $0.role == "AXSheet" } }
}

/// What `PagesDialog` reads of a window (tests have their own).
protocol WindowElement {
    var role: String { get }
    var children: [Self] { get }
    func string(_ attribute: String) -> String
}

extension AXElement: WindowElement {}
