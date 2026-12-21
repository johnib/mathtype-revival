import AppKit
import MathCore
import MathLayout

/// Format > Color (docs/reference/mathtype6-mac-ui.md section 4, #164): the basic colors, then
/// Other… (a color well). The status bar shows the color at the insertion point. Black is the
/// default and is stored as no color. Names and values: best guess, not verified on 6.7h
/// (MathType 7 lists the basic colors; we use the pure RGB primaries and secondaries).
@MainActor
public enum ColorMenu {
    public static let title = "Color"
    public static let otherTitle = "Other…"

    /// The basic colors, in menu order. The item tag is the index.
    nonisolated public static let colors: [(name: String, color: EquationColor)] = [
        ("Black", .black),
        ("Red", EquationColor(red: 255, green: 0, blue: 0)),
        ("Green", EquationColor(red: 0, green: 255, blue: 0)),
        ("Blue", EquationColor(red: 0, green: 0, blue: 255)),
        ("Cyan", EquationColor(red: 0, green: 255, blue: 255)),
        ("Magenta", EquationColor(red: 255, green: 0, blue: 255)),
        ("Yellow", EquationColor(red: 255, green: 255, blue: 0)),
    ]

    static func menu() -> NSMenu {
        let m = NSMenu(title: title)
        for (i, c) in colors.enumerated() {
            m.addItem(withTitle: c.name, action: #selector(EquationView.setColorFromMenu(_:)), keyEquivalent: "").tag = i
        }
        m.addItem(.separator())
        m.addItem(withTitle: otherTitle, action: #selector(EquationView.otherColor(_:)), keyEquivalent: "")
        return m
    }

    /// The status bar name of a color: a basic color's name, else "#RRGGBB"; nil is Black.
    nonisolated public static func name(_ color: EquationColor?) -> String {
        let c = color ?? .black
        return colors.first { $0.color == c }?.name ?? c.hex
    }

    /// Other…: a color well in an alert, starting from `start`. Nil: cancelled.
    public static func run(_ start: EquationColor?) -> EquationColor? {
        let alert = NSAlert()
        alert.messageText = "Color"
        alert.informativeText = "Choose the color for the selection or the next characters."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let well = NSColorWell(frame: NSRect(x: 0, y: 0, width: 60, height: 28))
        well.color = NSColor(cgColor: Renderer.cgColor(start ?? .black)) ?? .black
        alert.accessoryView = well
        guard Presentation.presenter.runModal(alert) == .alertFirstButtonReturn else { return nil }
        return rgb(well.color)
    }

    /// An AppKit color as 8-bit sRGB.
    public static func rgb(_ color: NSColor) -> EquationColor {
        let c = color.usingColorSpace(.sRGB) ?? .black
        func byte(_ v: CGFloat) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        return EquationColor(red: byte(c.redComponent), green: byte(c.greenComponent), blue: byte(c.blueComponent))
    }
}

extension EquationView {
    /// Format > Color: colors the selection or the next typed characters.
    @discardableResult
    public func applyColor(_ color: EquationColor?) -> Bool {
        var s = state
        guard s.applyColor(color) else { return false }
        state = s
        return true
    }

    @objc public func setColorFromMenu(_ sender: NSMenuItem) {
        guard ColorMenu.colors.indices.contains(sender.tag) else { return }
        applyColor(ColorMenu.colors[sender.tag].color)
    }

    @objc public func otherColor(_ sender: Any?) {
        let current = state.currentColors.count == 1 ? state.currentColors.first! : nil
        guard let c = colorPrompt(current) else { return }
        applyColor(c)
    }

    /// Check marks for Format > Color: the color of the selection (none if mixed) or of the next
    /// characters. Returns nil for other items.
    func validateColor(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(setColorFromMenu(_:)):
            let colors = state.currentColors
            let c = ColorMenu.colors.indices.contains(item.tag) ? ColorMenu.colors[item.tag].color : nil
            item.state = colors.count == 1 && (colors.first! ?? .black) == c ? .on : .off
            return true
        case #selector(otherColor(_:)):
            return true
        default:
            return nil
        }
    }
}
