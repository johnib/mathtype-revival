// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// The numbers in the fields of all dialogs (#505): read and written with the decimal sign of the
/// region. A point works in each region.
enum FieldValue {
    /// For a test: the region.
    @TaskLocal static var testLocale: Locale?
    static var locale: Locale { testLocale ?? .current }

    /// A number as a field shows it: up to 6 digits, no grouping.
    static func text(_ v: Double, locale: Locale = locale) -> String {
        v.formatted(.number.locale(locale).precision(.significantDigits(1...6)).grouping(.never))
    }

    /// The number in `text`, and the unit after it when it is one of `units`. Nil: not a number.
    /// Only digits with one decimal sign: 1e3, 0x10 and grouping (1,000) are not numbers here.
    static func read(_ text: String, units: [String] = [], locale: Locale = locale) -> (value: Double, unit: String?)? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var unit: String?
        if let u = units.first(where: { t.lowercased().hasSuffix($0) }) {
            unit = u
            t = String(t.dropLast(u.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var plain = ""
        if let sign = t.first, sign == "-" || sign == "\u{2212}" { plain = "-"; t.removeFirst() }
        var hasPoint = false, hasDigit = false
        for c in t {
            if let d = c.wholeNumberValue, (0...9).contains(d), c.unicodeScalars.first?.properties.numericType == .decimal {
                plain += String(d)
                hasDigit = true
            } else if !hasPoint, c == "." || String(c) == locale.decimalSeparator {
                plain += "."
                hasPoint = true
            } else {
                return nil
            }
        }
        guard hasDigit, let v = Double(plain), v.isFinite else { return nil }
        return (v, unit)
    }
}

/// What a number field takes, and the line that says so.
struct NumberRule {
    var name: String
    var range: ClosedRange<Double>
    /// "pt" or "%": can follow the number.
    var unit = ""
    var whole = false

    func value(_ text: String) -> Double? {
        guard let v = FieldValue.read(text, units: unit.isEmpty ? [] : [unit])?.value, range.contains(v),
              !whole || v == v.rounded() else { return nil }
        return v
    }

    @MainActor func value(_ field: NSTextField) -> Double? { value(field.stringValue) }

    var message: String {
        "\(name): type a \(whole ? "whole " : "")number from \(FieldValue.text(range.lowerBound)) to "
            + "\(FieldValue.text(range.upperBound))\(unit.isEmpty ? "" : " " + unit)."
    }

    /// The problem of `field`, or nil when its value is good.
    @MainActor func problem(_ field: NSTextField) -> FieldProblem? {
        value(field) == nil ? FieldProblem(field: field, message: message) : nil
    }
}

/// A value that a dialog cannot take: OK and Apply do nothing, and the dialog stays open.
struct FieldProblem {
    let field: NSTextField
    /// One short line: what the field takes.
    let message: String
}

/// Marks the field with the bad value and says why, until the user types in it (#505).
@MainActor
final class FieldMark {
    private var field: NSTextField?
    private var observer: NSObjectProtocol?
    /// Shows the line; nil takes it away.
    private let say: (String?) -> Void

    init(say: @escaping (String?) -> Void) { self.say = say }

    isolated deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func show(_ p: FieldProblem) {
        clear()
        AlertSound.play()
        field = p.field
        p.field.wantsLayer = true
        p.field.layer?.borderColor = NSColor.systemRed.cgColor
        p.field.layer?.borderWidth = 1.5
        say(p.message)
        p.field.scrollToVisible(p.field.bounds)
        p.field.window?.makeFirstResponder(p.field)
        p.field.selectText(nil)
        NSAccessibility.post(element: p.field, notification: .announcementRequested,
                             userInfo: [.announcement: p.message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        observer = NotificationCenter.default.addObserver(
            forName: NSControl.textDidChangeNotification, object: p.field, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.clear() }
            }
    }

    func clear() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        guard let field else { return }
        field.layer?.borderWidth = 0
        self.field = nil
        say(nil)
    }

    static func isMarked(_ field: NSTextField) -> Bool { (field.layer?.borderWidth ?? 0) > 0 }
}

/// Keeps an alert open while a value in it is bad: its OK button first asks `problem`. The line takes
/// the place of the alert's text.
@MainActor
final class AlertCheck: NSObject {
    private let alert: NSAlert
    private let problem: () -> FieldProblem?
    private let mark: FieldMark
    private weak var okTarget: AnyObject?
    private let okAction: Selector?

    init(_ alert: NSAlert, problem: @escaping () -> FieldProblem?) {
        self.alert = alert
        self.problem = problem
        let text = alert.informativeText
        mark = FieldMark { [weak alert] in
            alert?.informativeText = $0 ?? text
            alert?.layout()
        }
        let ok = alert.buttons[0]
        okTarget = ok.target
        okAction = ok.action
        super.init()
        ok.target = self
        ok.action = #selector(okPressed(_:))
    }

    @objc func okPressed(_ sender: Any?) {
        if let p = problem() { mark.show(p); return }
        mark.clear()
        // The alert's own action ends its modal session.
        if let okAction, NSApp.modalWindow === alert.window { NSApp.sendAction(okAction, to: okTarget, from: sender) }
    }
}
