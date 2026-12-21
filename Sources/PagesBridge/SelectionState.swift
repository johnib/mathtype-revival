import ApplicationServices
import Diagnostics

/// Whether Pages has a non-empty selection. Key events and AX calls reach Pages on different
/// paths, so an AX step right after a key can run before Pages has handled the key (#114).
/// Reading the selection state through AX tells when the key is done.
@MainActor
public protocol SelectionReading {
    /// true: something is selected; false: a caret; nil: cannot tell.
    func hasSelection(pid: pid_t) -> Bool?
    /// False when no read can ever answer (no Accessibility): then nil is final, not "busy".
    var canRead: Bool { get }
}

public extension SelectionReading {
    var canRead: Bool { true }
}

/// Reads Edit > Copy in Pages' menu bar: Pages enables it only for a non-empty selection, and
/// AX reports the state as it is now, without opening the menu (checked on screen).
public final class MenuSelectionReader: SelectionReading {
    /// The Copy menu item found last (one AX call per read after the first, #137).
    private var cached: (pid: pid_t, copy: AXElement)?
    /// The lookup failure is recorded once per reader, not on each poll.
    private var reportedLookupFailure = false

    /// Edit > Copy was not found by its English titles in a menu bar that has items (#320).
    /// An empty bar, or titles that did not come, is Pages not answering, not a lookup failure.
    static func lookupFailed(barTitles: [String?], editFound: Bool, copyFound: Bool) -> Bool {
        guard barTitles.contains(where: { $0?.isEmpty == false }) else { return false }
        return !editFound || !copyFound
    }

    public init() {}

    public var canRead: Bool { AXIsProcessTrusted() }

    public func hasSelection(pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        if let c = cached, c.pid == pid, let enabled = c.copy.value(kAXEnabledAttribute) as? Bool {
            return enabled
        }
        cached = nil
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        guard let bar = app.element(kAXMenuBarAttribute) else { return nil } // no answer (busy)
        let barTitles = bar.children.map { $0.string(kAXTitleAttribute) }
        let edit = bar.children.first(where: { $0.string(kAXTitleAttribute) == "Edit" })
        let copy = edit?.children.first?.children.first(where: { $0.string(kAXTitleAttribute) == "Copy" })
        // The menu bar answered, but not with the English titles: a Pages in another language.
        if Self.lookupFailed(barTitles: barTitles, editFound: edit != nil, copyFound: copy != nil),
           !reportedLookupFailure {
            reportedLookupFailure = true
            Flow.menuLookupFailed(.editCopy)
        }
        guard let copy, let enabled = copy.value(kAXEnabledAttribute) as? Bool else { return nil }
        AXUIElementSetMessagingTimeout(copy.ref, 0.5)
        cached = (pid, copy)
        return enabled
    }
}

/// Whether Pages shows a sheet or a dialog (#180).
@MainActor
public protocol DialogReading {
    /// true: a sheet or dialog is up; false: none; nil: cannot tell.
    func showsDialog(pid: pid_t) -> Bool?
}

/// Reads Pages' windows: a sheet on the focused or main window, or a dialog window in front.
public struct PagesDialogReader: DialogReading {
    public init() {}

    public func showsDialog(pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        let focused = app.element(kAXFocusedWindowAttribute)
        // Pages' close sheet ("Do you want to keep this new document?") is the focused window
        // itself, role AXSheet (checked on screen, #180).
        if let f = focused {
            if f.role == "AXSheet" { return true }
            let sub = f.string(kAXSubroleAttribute)
            if sub == kAXDialogSubrole || sub == kAXSystemDialogSubrole { return true }
        }
        guard let win = app.element(kAXMainWindowAttribute) ?? focused else { return nil }
        return win.children.contains { $0.role == "AXSheet" }
    }
}

/// Whether Pages has a text insertion point (#449). With nothing selected (Esc: the Format
/// sidebar says "Nothing selected"), Edit > Copy is off as it is for a caret, but a paste goes
/// in as a floating object in the middle of the page.
@MainActor
public protocol TextCaretReading {
    /// true: the focus is in text (a caret or a text selection); false: it is not; nil:
    /// cannot tell (no answer): then the commit goes on as before.
    func hasTextFocus(pid: pid_t) -> Bool?
}

/// Reads Insert > Line Break in Pages' menu bar: Pages enables it only with a text insertion
/// point (a caret or a text selection) and turns it off with nothing selected. Checked on
/// screen (Pages 15, #449): caret on, text selection on, Esc ("Nothing selected") off. The
/// focused element does not tell: it is the page's scroll area in both states. Menu titles
/// other than English (or no answer): nil, and the commit goes on as before.
public final class MenuTextCaretReader: TextCaretReading {
    private var cached: (pid: pid_t, item: AXElement)?

    public init() {}

    public func hasTextFocus(pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        if let c = cached, c.pid == pid, let enabled = c.item.value(kAXEnabledAttribute) as? Bool { return enabled }
        cached = nil
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        guard let bar = app.element(kAXMenuBarAttribute) else { return nil }
        let insert = bar.children.first { $0.string(kAXTitleAttribute) == "Insert" }
        guard let item = insert?.children.first?.children.first(where: { $0.string(kAXTitleAttribute) == "Line Break" }),
              let enabled = item.value(kAXEnabledAttribute) as? Bool else { return nil }
        AXUIElementSetMessagingTimeout(item.ref, 0.5)
        cached = (pid, item)
        return enabled
    }
}
