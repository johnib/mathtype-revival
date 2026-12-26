// SPDX-License-Identifier: LicenseRef-MITNC-1.0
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

/// What Pages did last, as Edit > Undo names it: "Undo Typing", "Undo Paste". It tells that a key is handled
/// with no selection, which the user would see (#673).
@MainActor
public protocol LastActionReading {
    /// The title of Edit > Undo, in the language of Pages. nil: cannot tell. Pages brings it up to date after a
    /// key that it does not use (`KeySender.Key.forTheMenus`), about 0.1 s later (measured).
    func lastAction(pid: pid_t) -> String?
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

    public var canRead: Bool { AccessibilityPermission.isGranted }

    private var undo: (pid: pid_t, item: AXElement)?

    /// The reads in a row with no answer in one flow, and the longest of them. The close uses the reader of the open.
    private var flow: TraceID?
    private var failures = 0
    private var longest = Duration.zero

    public func hasSelection(pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let start = ContinuousClock.now
        let (enabled, stage, error) = read(pid)
        if let enabled {
            (failures, longest) = (0, .zero)
            return enabled
        }
        if let now = Flow.current?.traceID, now != flow { (flow, failures, longest) = (now, 0, .zero) }
        failures += 1
        longest = max(longest, start.duration(to: .now))
        Flow.selectionReadFailed(stage, axError: Int(error.rawValue), inARow: failures, longestMs: Int(longest / .milliseconds(1)))
        return nil
    }

    private func read(_ pid: pid_t) -> (Bool?, MenuReadStage, AXError) {
        if let c = cached, c.pid == pid, let enabled = c.copy.value(kAXEnabledAttribute) as? Bool {
            return (enabled, .enabledState, .success)
        }
        cached = nil
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        let menuBar = app.read(kAXMenuBarAttribute)
        guard let ref = menuBar.value, CFGetTypeID(ref) == AXUIElementGetTypeID() else {
            return (nil, .menuBar, menuBar.error) // refused, or no answer (busy)
        }
        let bar = AXElement(ref as! AXUIElement) // swiftlint:disable:this force_cast
        let items = bar.read(kAXChildrenAttribute)
        let titles = ((items.value as? [AXUIElement]) ?? []).map { (AXElement($0), AXElement($0).read(kAXTitleAttribute)) }
        let barTitles = titles.map { $0.1.value as? String }
        let edit = titles.first { $0.1.value as? String == "Edit" }?.0
        // The menu in the item "Edit", and what is in it.
        let menu = edit?.read(kAXChildrenAttribute)
        let entries = (menu?.value as? [AXUIElement])?.first.map { AXElement($0).read(kAXChildrenAttribute) }
        let copy = ((entries?.value as? [AXUIElement]) ?? []).map(AXElement.init).first { $0.string(kAXTitleAttribute) == "Copy" }
        // The menu bar answered, but not with the English titles: a Pages in another language.
        if Self.lookupFailed(barTitles: barTitles, editFound: edit != nil, copyFound: copy != nil),
           !reportedLookupFailure {
            reportedLookupFailure = true
            Flow.menuLookupFailed(.editCopy)
        }
        guard barTitles.contains(where: { $0?.isEmpty == false }) else {
            return (nil, .titles, titles.first?.1.error ?? items.error)
        }
        guard edit != nil else { return (nil, .editMenu, .success) }
        guard let copy else { return (nil, .copyItem, entries?.error ?? menu?.error ?? .success) }
        let state = copy.read(kAXEnabledAttribute)
        guard let enabled = state.value as? Bool else { return (nil, .enabledState, state.error) }
        AXUIElementSetMessagingTimeout(copy.ref, 0.5)
        cached = (pid, copy)
        return (enabled, .enabledState, .success)
    }
}

extension MenuSelectionReader: LastActionReading {
    public func lastAction(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        if let u = undo, u.pid == pid, let title = u.item.value(kAXTitleAttribute) as? String { return title }
        undo = nil
        let bar = AXElement.application(pid: pid, messagingTimeout: 0.5).element(kAXMenuBarAttribute)
        let edit = bar?.children.first { $0.string(kAXTitleAttribute) == "Edit" }
        // By its shortcut Cmd+Z: the title changes.
        let item = edit?.children.first?.children.first {
            $0.string(kAXMenuItemCmdCharAttribute) == "Z" && $0.value(kAXMenuItemCmdModifiersAttribute) as? Int == 0
        }
        guard let item, let title = item.value(kAXTitleAttribute) as? String, !title.isEmpty else { return nil }
        AXUIElementSetMessagingTimeout(item.ref, 0.5)
        undo = (pid, item)
        return title
    }
}

/// Whether Pages shows a sheet or a dialog (#180).
@MainActor
public protocol DialogReading {
    /// true: a sheet or dialog is up; false: none; nil: cannot tell.
    func showsDialog(pid: pid_t) -> Bool?
    /// What it is, after a yes (#480).
    func openDialog(pid: pid_t) -> PagesDialog
}

public extension DialogReading {
    func openDialog(pid: pid_t) -> PagesDialog { .other }
}

/// Reads Pages' windows: a sheet on the window with the keyboard, or a dialog that has it
/// (`PagesDialog.find`).
public struct PagesDialogReader: DialogReading {
    public init() {}

    public func showsDialog(pid: pid_t) -> Bool? { find(pid).map { $0 != nil } }

    public func openDialog(pid: pid_t) -> PagesDialog {
        if case .some(.some(let dialog)) = find(pid) { PagesDialog(of: dialog) } else { .other }
    }

    private func find(_ pid: pid_t) -> AXElement?? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        return PagesDialog.find(focused: app.element(kAXFocusedWindowAttribute), main: { app.element(kAXMainWindowAttribute) })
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
        guard let (item, enabled) = Self.lineBreakItem(pid: pid) else { return nil }
        cached = (pid, item)
        return enabled
    }

    /// Also off the main thread (`InsertionPoint`).
    nonisolated static func lineBreakItem(pid: pid_t) -> (item: AXElement, enabled: Bool)? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        guard let bar = app.element(kAXMenuBarAttribute) else { return nil }
        let insert = bar.children.first { $0.string(kAXTitleAttribute) == "Insert" }
        guard let item = insert?.children.first?.children.first(where: { $0.string(kAXTitleAttribute) == "Line Break" }),
              let enabled = item.value(kAXEnabledAttribute) as? Bool else { return nil }
        AXUIElementSetMessagingTimeout(item.ref, 0.5)
        return (item, enabled)
    }
}
