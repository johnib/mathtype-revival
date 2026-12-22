// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import ApplicationServices
import Diagnostics

/// Sets the Baseline Shift of the selected text. `BaselineShifter` does it in Pages through
/// AX; tests use a fake.
@MainActor
public protocol BaselineShifting {
    @discardableResult
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String)
    /// `apply` on a selection already at the default shift (`reset` just before): no Use
    /// Default again, which is one more Cmd+Z step in Pages (#231).
    @discardableResult
    func applyFromDefault(points: Double, pid: pid_t) throws -> (before: String, after: String)
    /// Baseline Shift 0 on the selection or caret. Returns the log text.
    func reset(pid: pid_t) throws -> String
}

public extension BaselineShifting {
    func applyFromDefault(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        try apply(points: points, pid: pid)
    }
    func reset(pid: pid_t) throws -> String {
        let r = try apply(points: 0, pid: pid)
        return "\(r.before) -> \(r.after)"
    }
}

/// Sets Format > Text > More Text Options > Baseline Shift on the current text selection in
/// the front Pages document, through the Accessibility API only (no clicks, no key events).
///
/// Precondition: the picture character is selected as text (the Format inspector shows a
/// "Text" tab). Element lookup uses English help strings and labels, because AXIdentifier
/// values in Pages are "_NS:nn" and not stable. Ported from docs/archive/spikes/phase2-ax/baseline.swift.
public struct BaselineShifter: Sendable {
    public static let moreTextOptionsHelp = "Show more text options."
    public static let popoverTitle = "More Text Options"
    public static let fieldLabel = "Baseline Shift"

    public var timeout: TimeInterval

    public init(timeout: TimeInterval = 2.0) { self.timeout = timeout }

    /// Returns the field value before and after.
    @discardableResult
    public func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        try Flow.child(.baselineShift) {
            guard AXIsProcessTrusted() else { throw PagesBridgeError.noAccessibilityPermission }
            // Menu items first: each open of the More Text Options popover grows Pages' SwiftUI
            // AttributeGraph, and after many opens in a long session Pages aborted in
            // -[NSPopover showRelativeToRect:] (#182). The popover is the fallback.
            if let r = try applyByMenu(points: points, pid: pid) { return r }
            return try applyByPopover(points: points, pid: pid)
        }
    }

    @discardableResult
    public func applyFromDefault(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        try Flow.child(.baselineShift) {
            guard AXIsProcessTrusted() else { throw PagesBridgeError.noAccessibilityPermission }
            if let r = try applyByMenu(points: points, pid: pid, useDefault: false) { return r }
            return try applyByPopover(points: points, pid: pid)
        }
    }

    /// Format > Font > Baseline: Use Default (0), then Lower or Raise once per point (each
    /// is exactly 1 pt, checked on screen: 13 x Lower read -13 pt). Nil when the shift is not
    /// whole points or the items are not there (then the popover is used).
    /// `useDefault` false: the selection is at the default shift already (#231).
    func applyByMenu(points: Double, pid: pid_t, useDefault: Bool = true) throws -> (before: String, after: String)? {
        let mouse = NoClickSince()
        let n = Int(points.rounded())
        guard Double(n) == points, abs(n) <= 200 else { return nil }
        var t = StepTimes()
        defer { Diag.log(.baseline, .info, "baseline shift \(n) pt by menu times (ms): \(t)") }
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        func item(_ menu: AXElement?, _ title: String) -> AXElement? {
            menu?.children.first?.children.first { $0.string(kAXTitleAttribute) == title }
        }
        let step = n < 0 ? "Lower" : "Raise"
        // Short calls, retried: Pages may still be in its stall after an activation (#137).
        guard let items = try? AXElement.wait(.baselineMenu, timeout: timeout + 3, { () -> (AXElement, AXElement)? in
            let format = app.element(kAXMenuBarAttribute)?.children.first { $0.string(kAXTitleAttribute) == "Format" }
            let baseline = item(item(format, "Font"), "Baseline")
            guard let use = item(baseline, "Use Default"), let move = item(baseline, step) else { return nil }
            return (use, move)
        }) else {
            // Format > Font > Baseline not found by its English titles: the popover is used (#320).
            Flow.menuLookupFailed(.formatBaseline)
            return nil
        }
        t.mark("find")
        AXUIElementSetMessagingTimeout(app.ref, Float(timeout))
        guard items.0.value(kAXEnabledAttribute) as? Bool != false else { return nil }
        let use = { try items.0.perform(.press, .baselineUseDefault) }
        let move = { try items.1.perform(.press, n < 0 ? .baselineLower : .baselineRaise) }
        try mouse.run((useDefault ? [use] : []) + Array(repeating: move, count: abs(n)))
        t.mark("press")
        return ("?", Self.fieldText(points: points) + " (menu)")
    }

    func applyByPopover(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        let mouse = NoClickSince()
        var t = StepTimes()
        defer { Diag.log(.baseline, .info, "baseline shift \(Self.fieldText(points: points)) times (ms): \(t)") }
        // Short calls, retried: right after an activation change Pages answers no AX call
        // for 1.5-2.3 s; a 2 s call waited out the whole timeout (#137).
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        guard let win = try? AXElement.wait(.pagesWindow, timeout: timeout + 3, {
            app.element(kAXMainWindowAttribute) ?? app.element(kAXFocusedWindowAttribute)
        }) else { throw PagesBridgeError.noPagesWindow }
        // Pages answers again: the normal timeout for the steps that change things.
        AXUIElementSetMessagingTimeout(app.ref, Float(timeout))
        t.mark("window")
        func seg(_ e: AXElement, _ desc: String) -> Bool {
            e.role == kAXRadioButtonRole && e.string(kAXDescriptionAttribute) == desc
        }
        func moreButton() -> AXElement? {
            win.find { $0.role == kAXButtonRole && $0.string(kAXHelpAttribute) == Self.moreTextOptionsHelp }
        }

        // The gear is there only on Format > Text > Style: then steps 1-3 have nothing to do
        // (one tree walk instead of four, #144).
        let shown = moreButton()
        // 1. Format inspector visible.
        if shown == nil, win.find({ seg($0, "Text") }) == nil {
            if let fmt = win.find({ seg($0, "Format") }) {
                if fmt.string(kAXValueAttribute) != "1" { try fmt.perform(.press, .formatToolbarButton) }
            } else {
                // Toolbar hidden: View > Inspector > Format.
                guard let bar = app.element(kAXMenuBarAttribute),
                      let view = bar.children.first(where: { $0.string(kAXTitleAttribute) == "View" }),
                      let insp = view.find({ $0.string(kAXTitleAttribute) == "Inspector" }),
                      let item = insp.find({ $0.role == kAXMenuItemRole && $0.string(kAXTitleAttribute) == "Format" })
                else { throw PagesBridgeError.axElementNotFound(.formatInspector) }
                try item.perform(.press, .formatInspectorMenu)
            }
        }
        t.mark("format")
        if shown == nil {
            // 2. Text tab (present only when the selection is text, not an object; see #7).
            let textTab = try AXElement.wait(.formatTextTab, timeout: timeout) { win.find { seg($0, "Text") } }
            if textTab.string(kAXValueAttribute) != "1" { try textTab.perform(.press, .textTab) }
            // 3. Style sub-tab.
            if moreButton() == nil, let style = win.find({ seg($0, "Style") }) {
                try style.perform(.press, .styleSubTab)
            }
        }
        t.mark("tabs")
        // 4. Gear button -> popover.
        let gear = try shown ?? AXElement.wait(.moreTextOptionsButton, timeout: timeout) { moreButton() }
        t.mark("gear")
        func popover() -> AXElement? {
            win.find { p in
                p.role == "AXPopover" && p.find { $0.string(kAXValueAttribute) == Self.popoverTitle } != nil
            }
        }
        let pop = try openPopover(gear: gear, popover: popover)
        t.mark("open")
        defer {
            // Close the popover: AXCancel, else press the gear again.
            if (try? pop.perform(.cancel, .popover)) == nil { try? gear.perform(.press, .gearClose) }
            // Gone when its element no longer answers: one AX call per poll, not a tree walk.
            _ = try? AXElement.wait(.popoverClose, timeout: 1.0, interval: 0.01) { pop.role.isEmpty ? true : nil }
            t.mark("close")
        }
        // 5. The text field after the "Baseline Shift" label.
        let kids = pop.children
        guard let li = kids.firstIndex(where: {
            $0.role == kAXStaticTextRole && $0.string(kAXValueAttribute) == Self.fieldLabel
        }), let field = kids[(li + 1)...].first(where: { $0.role == kAXTextFieldRole })
        else { throw PagesBridgeError.axElementNotFound(.baselineShiftField) }

        t.mark("field")
        let before = field.string(kAXValueAttribute)
        let text = Self.fieldText(points: points)
        try? field.set(.focused, kCFBooleanTrue, .baselineShiftFocus)
        try mouse.run([
            { try field.set(.value, text as CFString, .baselineShift) },
            { try field.perform(.confirm, .baselineShift) },
        ])
        var last = before
        let after: String
        do {
            after = try AXElement.wait(.baselineShiftValue, timeout: timeout, interval: 0.01) { () -> String? in
                last = field.string(kAXValueAttribute)
                return Self.parse(last) == Self.parse(text) ? last : nil
            }
        } catch {
            throw PagesBridgeError.valueMismatch(expected: text, actual: "\(last) (was \(before))")
        }
        t.mark("set")
        return (before, after)
    }

    /// Presses the gear and waits for the popover. The gear must be inside the visible part
    /// of the inspector: for a gear scrolled out of view Pages shows no popover, and after
    /// that the gear of that window opens none again, not even on a click (#103). So the
    /// inspector is scrolled to the top first. One more press if the popover does not come.
    func openPopover(gear: AXElement, popover: () -> AXElement?) throws -> AXElement {
        if let pop = popover() { return pop }
        for attempt in 1...2 {
            Self.scrollIntoView(gear)
            try gear.perform(.press, .moreTextOptionsButton)
            do {
                return try AXElement.wait(.moreTextOptionsPopover, timeout: timeout) { popover() }
            } catch where attempt == 1 {
                continue
            }
        }
        // A popover that comes late would take the next keys: close it.
        if let late = popover(), (try? late.perform(.cancel, .latePopover)) == nil {
            try? gear.perform(.press, .gearClose)
        }
        throw PagesBridgeError.axTimeout(.moreTextOptionsPopover)
    }

    /// Scrolls the inspector so `element` is fully in view, if it is not.
    static func scrollIntoView(_ element: AXElement) {
        var area: AXElement? = element.element(kAXParentAttribute)
        while let a = area, a.role != kAXScrollAreaRole { area = a.element(kAXParentAttribute) }
        guard let area, let bar = area.element(kAXVerticalScrollBarAttribute),
              let f = element.frame, let visible = area.frame, !isVisible(f, in: visible) else { return }
        try? bar.set(.value, 0 as CFNumber, .inspectorScroll)
    }

    /// True when `rect` lies fully inside `visible` (screen coordinates).
    public static func isVisible(_ rect: CGRect, in visible: CGRect) -> Bool {
        !rect.isEmpty && visible.contains(rect)
    }

    /// "-3 pt", "-2.7 pt". Pages shows one decimal.
    public static func fieldText(points: Double) -> String {
        let r = (points * 10).rounded() / 10
        let n = r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
        return n + " pt"
    }

    /// Parses "−3 pt" (Unicode minus) or "-2.7 pt".
    public static func parse(_ s: String) -> Double? {
        let t = s.replacingOccurrences(of: "\u{2212}", with: "-")
            .replacingOccurrences(of: "pt", with: "")
            .trimmingCharacters(in: .whitespaces)
        return Double(t)
    }
}

/// A Baseline Shift step waits for Pages' menus. After a click in Pages the selection is another one, and
/// the rest of the step would go there.
struct NoClickSince {
    private let presses = LiveSystem.input.mouse().presses

    /// Looks before each of `changes`.
    func run(_ changes: [() throws -> Void]) throws {
        for change in changes {
            guard LiveSystem.input.mouse().presses == presses else { throw PagesBridgeError.mouseUsed(pasted: true) }
            try change()
        }
    }
}

// In an extension, so the struct does not become main-actor isolated.
extension BaselineShifter: BaselineShifting {
    /// Format > Font > Baseline > Use Default: one menu press, no popover (#137). Pages
    /// sets the Baseline Shift to 0 with it (checked on screen).
    public func reset(pid: pid_t) throws -> String {
        try Flow.child(.baselineShift) { try resetByMenu(pid: pid) }
    }

    private func resetByMenu(pid: pid_t) throws -> String {
        guard AXIsProcessTrusted() else { throw PagesBridgeError.noAccessibilityPermission }
        let mouse = NoClickSince()
        var t = StepTimes()
        defer { Diag.log(.baseline, .info, "baseline use default times (ms): \(t)") }
        // Short calls, retried: right after an activation change Pages answers no AX call
        // for 1.5-2.3 s (#137).
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        func item(_ menu: AXElement?, _ title: String) -> AXElement? {
            menu?.children.first?.children.first { $0.string(kAXTitleAttribute) == title }
        }
        let use = try AXElement.wait(.baselineUseDefault, timeout: timeout + 3) { () -> AXElement? in
            let format = app.element(kAXMenuBarAttribute)?.children.first { $0.string(kAXTitleAttribute) == "Format" }
            return item(item(item(format, "Font"), "Baseline"), "Use Default")
        }
        t.mark("find")
        try mouse.run([{ try use.perform(.press, .baselineUseDefault) }])
        t.mark("press")
        return "Use Default"
    }
}
