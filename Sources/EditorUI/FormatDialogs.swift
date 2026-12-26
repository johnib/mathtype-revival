// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore

/// Format > Line Spacing… (#219): baseline-to-baseline spacing of the pile line with the
/// insertion point, from the line above. Units in, cm, pt, pi and percent of Full, "Default
/// Settings" restores 150% (MathType 7 docs, DL7).
@MainActor
public final class LineSpacingDialog {
    /// The units, in popup order, and their size in points (nil: percent of Full).
    public static let units: [(title: String, points: Double?)] = [
        ("in", 72), ("cm", 72 / 2.54), ("pt", 1), ("pi", 12), ("%", nil),
    ]
    public static let defaultPercent = 150.0

    public let alert: NSAlert
    public let valueField: NSTextField
    public let unitPopup: NSPopUpButton
    public let defaultButton: NSButton
    let fullPoints: Double
    private var check: AlertCheck!
    static let range = 1...Equation.spacingRange.upperBound

    public init(percent: Double, fullPoints: Double) {
        self.fullPoints = fullPoints
        alert = AppAlert.editorDialog()
        alert.messageText = "Line Spacing"
        alert.informativeText = "Spacing of the current line, baseline to baseline from the line above."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        valueField = NSTextField(string: FieldValue.text(percent))
        valueField.widthAnchor.constraint(equalToConstant: 70).isActive = true
        valueField.setAccessibilityIdentifier("lineSpacing.value")
        valueField.setAccessibilityName("Line spacing")
        unitPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        unitPopup.addItems(withTitles: Self.units.map(\.title))
        unitPopup.selectItem(withTitle: "%")
        unitPopup.setAccessibilityName("Unit")
        defaultButton = NSButton(title: "Default Settings", target: nil, action: nil)
        let row = NSStackView(views: [valueField, unitPopup])
        let stack = NSStackView(views: [row, defaultButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.frame = NSRect(x: 0, y: 0, width: 220, height: 64)
        alert.accessoryView = stack
        alert.window.initialFirstResponder = valueField
        defaultButton.target = self
        defaultButton.action = #selector(resetToDefault(_:))
        check = AlertCheck(alert) { [weak self] in self?.problem }
    }

    @objc public func resetToDefault(_ sender: Any?) {
        unitPopup.selectItem(withTitle: "%")
        valueField.stringValue = FieldValue.text(Self.defaultPercent)
    }

    /// The value in percent of Full, or nil when it is not a number or out of the limits. A unit typed
    /// after the number counts, not the one in the popup.
    public var percent: Double? {
        guard let (v, typed) = FieldValue.read(valueField.stringValue, units: Self.units.map(\.title)) else { return nil }
        let percent = percent(v, in: typed ?? unitPopup.titleOfSelectedItem)
        // 1200 pt can come out as 10000.000000000002 %.
        return Self.range.contains((percent * 1e6).rounded() / 1e6) ? percent : nil
    }

    private func percent(_ v: Double, in unit: String?) -> Double {
        guard let points = Self.units.first(where: { $0.title == unit })?.points else { return v }
        return v * points / fullPoints * 100
    }

    private var problem: FieldProblem? {
        guard percent == nil else { return nil }
        let unit = unitPopup.titleOfSelectedItem ?? "%"
        // The limits in the unit of the popup, to 2 digits inside them.
        func limit(_ percent: Double, _ rule: FloatingPointRoundingRule) -> Double {
            let v = percent / self.percent(1, in: unit)
            let step = pow(10, floor(log10(v)) - 1)
            return ((v / step * 1e6).rounded() / 1e6).rounded(rule) * step
        }
        let rule = NumberRule(name: "Line spacing", range: limit(Self.range.lowerBound, .up)...limit(Self.range.upperBound, .down), unit: unit)
        return FieldProblem(field: valueField, message: rule.message)
    }

    public static func run(percent: Double, fullPoints: Double) -> Double? {
        let d = LineSpacingDialog(percent: percent, fullPoints: fullPoints)
        guard Presentation.presenter.runModal(d.alert) == .alertFirstButtonReturn else { return nil }
        return d.percent
    }
}

/// Format > Fence Alignment… (#219): the three choices of the MathType 7 dialog (DL7), for the
/// fence that is selected or holds the insertion point, and the defaults for new fences
/// ("pointy" ⟨ ⟩ and the others). The 6.x defaults are not documented: both start at the first
/// choice, this app's fence layout before #219.
@MainActor
public final class FenceAlignmentDialog {
    /// Short names for the default popups: the radio titles ran past the alert's edge (#238).
    public static let shortNames: [FenceAlignment: String] = [
        .axis: "On the axis", .content: "Fit to contents", .centered: "Fit, then center",
    ]
    public static let choices: [(FenceAlignment, String)] = [
        (.axis, "Center the fence on the math axis, covering the contents"),
        (.content, "Fit the fence to the contents"),
        (.centered, "Fit the fence to the contents, then center it all on the math axis"),
    ]

    public let alert: NSAlert
    public let radios: [NSButton]
    public let pointyPopup: NSPopUpButton
    public let otherPopup: NSPopUpButton

    /// `current`: the fence's alignment, or nil when no fence is selected or around the
    /// insertion point (then only the defaults can change).
    public init(current: FenceAlignment?, defaults: FenceDefaults) {
        alert = AppAlert.editorDialog()
        alert.messageText = "Fence Alignment"
        alert.informativeText = current == nil ? "No fence is selected: only the defaults for new fences change."
                                               : "How the fence lines up with the line around it."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        radios = Self.choices.map { NSButton(radioButtonWithTitle: $0.1, target: nil, action: nil) }
        for (i, r) in radios.enumerated() {
            r.state = Self.choices[i].0 == (current ?? .axis) ? .on : .off
            r.isEnabled = current != nil
        }
        func popup(_ a: FenceAlignment) -> NSPopUpButton {
            let p = NSPopUpButton(frame: .zero, pullsDown: false)
            p.addItems(withTitles: Self.choices.map { Self.shortNames[$0.0]! })
            p.selectItem(at: Self.choices.firstIndex { $0.0 == a } ?? 0)
            return p
        }
        pointyPopup = popup(defaults.pointy)
        otherPopup = popup(defaults.other)
        let grid = NSGridView(views: [("New pointy fences (⟨ ⟩):", pointyPopup), ("Other new fences:", otherPopup)].map { title, p in
            p.setAccessibilityName(title)
            return [NSTextField(labelWithString: title), p]
        })
        let stack = NSStackView(views: radios + [grid])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.frame = NSRect(x: 0, y: 0, width: 520, height: 150)
        alert.accessoryView = stack
        for r in radios {
            r.target = self
            r.action = #selector(radioChanged(_:))
        }
    }

    @objc func radioChanged(_ sender: NSButton) {
        for r in radios { r.state = r === sender ? .on : .off }
    }

    public var alignment: FenceAlignment {
        Self.choices[radios.firstIndex { $0.state == .on } ?? 0].0
    }

    public var defaults: FenceDefaults {
        FenceDefaults(pointy: Self.choices[max(pointyPopup.indexOfSelectedItem, 0)].0,
                      other: Self.choices[max(otherPopup.indexOfSelectedItem, 0)].0)
    }

    public static func run(current: FenceAlignment?, defaults: FenceDefaults) -> (FenceAlignment?, FenceDefaults)? {
        let d = FenceAlignmentDialog(current: current, defaults: defaults)
        guard Presentation.presenter.runModal(d.alert) == .alertFirstButtonReturn else { return nil }
        return (current == nil ? nil : d.alignment, d.defaults)
    }
}

extension EquationView {
    /// The fence the Fence Alignment dialog changes: selected, else around the insertion point.
    var currentFenceAlignment: FenceAlignment? {
        if let r = state.selection, r.count == 1, let t = state.currentSlot.items[r.lowerBound].template, t.kind.isFence {
            return t.fenceAlignment ?? .axis
        }
        var path = state.cursor.path
        while let p = path.parent {
            if let t = state.equation.slot(at: p.path)?.items[p.item].template, t.kind.isFence { return t.fenceAlignment ?? .axis }
            path = p.path
        }
        return nil
    }

    /// The pile line around the insertion point has a Line Spacing (nil: not in a pile).
    var currentLineSpacing: Double?? {
        var path = state.cursor.path
        while let p = path.parent {
            if state.equation.template(holding: path)?.kind == .pile { return .some(state.equation.slot(at: path)?.lineSpacing) }
            path = p.path
        }
        return nil
    }

    @objc public func lineSpacing(_ sender: Any?) {
        guard completeTeXEntry() else { return }
        guard let current = currentLineSpacing else { AlertSound.play(); return }
        let full = layoutEngine.sizes.fullPoints
        guard let v = lineSpacingPrompt(current ?? layoutEngine.spacing.lineSpacing, full) else { return }
        // Define Spacing's value is stored as none, so the line follows Define Spacing.
        perform(EditCommand.setLineSpacing(abs(v - layoutEngine.spacing.lineSpacing) < 1e-9 ? nil : v))
    }

    @objc public func fenceAlignment(_ sender: Any?) {
        guard completeTeXEntry() else { return }
        guard let (a, defaults) = fenceAlignmentPrompt(currentFenceAlignment, fenceDefaults) else { return }
        if defaults != fenceDefaults {
            fenceDefaults = defaults
            onFenceDefaultsChange?(defaults)
        }
        if let a, a != currentFenceAlignment { perform(EditCommand.setFenceAlignment(a)) }
    }

    @objc public func toggleInlineEquation(_ sender: Any?) {
        perform(EditCommand.setInline(!state.equation.isInline))
    }

    @objc public func resetNudge(_ sender: Any?) { perform(EditCommand.resetNudge) }

    /// Format menu: Inline Equation has a check mark. Line Spacing is on only in a pile line
    /// (outside one it could only beep, #441). Reset Nudge stays enabled, like Align Left:
    /// without a selection it beeps. Returns nil for other items.
    func validateFormatItems(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(lineSpacing(_:)): return currentLineSpacing != nil
        case #selector(fenceAlignment(_:)), #selector(resetNudge(_:)): return true
        case #selector(toggleInlineEquation(_:)):
            item.state = state.equation.isInline ? .on : .off
            return true
        default: return nil
        }
    }
}
