// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

// Editor feature use (#322): which features are used, never what was typed. Picks are counted
// per palette, not listed, so their order (which could show the equation) is never kept.

/// How an editor window ended.
public enum EditorOutcome: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    /// Close and Return put the equation in.
    case commit
    /// An emptied equation was removed from the document.
    case emptyRemove = "empty_remove"
    /// Closed without a commit (or the picture could not be made).
    case noCommit = "no_commit"
    /// An editor with no document (opened without Pages).
    case standalone
}

/// How long an editor window was open, as a range of seconds.
public enum SecondsBucket: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case under10 = "lt_10", under60 = "10_60", under300 = "60_300", under1800 = "300_1800", over1800 = "ge_1800"

    public init(seconds: Double) {
        switch seconds {
        case ..<10: self = .under10
        case ..<60: self = .under60
        case ..<300: self = .under300
        case ..<1_800: self = .under1800
        default: self = .over1800
        }
    }
}

/// What Edit > Copy put on the clipboard.
public enum ExportFormat: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case latex, mathml, picture
}

/// The preferences whose change is counted (an allowlist).
public enum PrefsKey: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case fastInsert = "fast_insert"
    case toolbarPart = "toolbar_part"
    case toolbar, ruler
    case showAll = "show_all"
    case showNesting = "show_nesting"
    case zoom
    case defineStyles = "define_styles"
    case defineSizes = "define_sizes"
    case defineSpacing = "define_spacing"
    case functionsRecognized = "functions_recognized"
    case customizeKeyboard = "customize_keyboard"
    case cutCopy = "cut_copy"
    case workspace
    case editColorMenu = "edit_color_menu"

    /// Only an on/off switch may say its new value. The dialogs (some hold free text: Functions
    /// Recognized, Customize Keyboard) say only that they changed.
    public var allowsValue: Bool {
        switch self {
        case .fastInsert, .toolbarPart, .toolbar, .ruler, .showAll, .showNesting: true
        default: false
        }
    }
}

public enum FeatureUse {
    /// Edit > Copy (picture) or Copy as LaTeX / MathML.
    public static func exportCopied(_ format: ExportFormat) {
        Telemetry.record(.exportCopied, [.exportFormat: .token(format)])
    }

    /// A counted preference changed. `value` goes out only for an on/off switch.
    public static func prefsChanged(_ key: PrefsKey, value: Bool? = nil) {
        Telemetry.record(.prefsChanged, attributes: attributes(key, value: value))
    }

    static func attributes(_ key: PrefsKey, value: Bool?) -> [TelemetryAttribute: TelemetryValue] {
        var a: [TelemetryAttribute: TelemetryValue] = [.prefsKey: .token(key)]
        if key.allowsValue, let value { a[.prefsValue] = .bool(value) }
        return a
    }
}

/// One editor window's use: picks per palette, shortcuts and undos, as counts. Reported once,
/// as `mtr.editor.closed`, when the window closes.
public final class EditorUsage: @unchecked Sendable {
    private let lock = NSLock()
    private let openedAt: Date
    private var picks: [TelemetryAttribute: Int] = [:]
    private var shortcuts = 0
    private var undos = 0
    private var keyTimes: [Double] = []
    private var pickTimes: [Double] = []
    private var freezes = 0
    private var longestFreeze = 0.0

    /// A main thread busy for this long is a freeze that a user can feel.
    public static let freezeMs = 100.0
    /// More times than this are not kept: the numbers do not change any more.
    static let mostTimes = 5_000

    public init(openedAt: Date = Date()) { self.openedAt = openedAt }

    /// A pick from a palette, the small bar or the tabbed bar: `source` is a
    /// `mtr.palette.picks.*` attribute (`TelemetryAttribute.palettePicks(for:)`).
    public func pick(_ source: TelemetryAttribute) {
        guard source.isPalettePicks else { return }
        lock.withLock { picks[source, default: 0] += 1 }
    }

    public func shortcut() { lock.withLock { shortcuts += 1 } }
    public func undo() { lock.withLock { undos += 1 } }

    /// The time from a key to the screen that shows it.
    public func keyShown(ms: Double) { lock.withLock { if keyTimes.count < Self.mostTimes { keyTimes.append(ms) } } }
    /// The same for a pick from the toolbar.
    public func pickShown(ms: Double) { lock.withLock { if pickTimes.count < Self.mostTimes { pickTimes.append(ms) } } }
    /// The main thread was busy without a break; only a freeze counts.
    public func busy(ms: Double) {
        guard ms > Self.freezeMs else { return }
        lock.withLock { freezes += 1; longestFreeze = max(longestFreeze, ms) }
    }

    /// The value that `share` of the times do not go over (nearest rank), in whole ms.
    static func percentile(_ share: Double, of times: [Double]) -> Int? {
        guard !times.isEmpty else { return nil }
        let rank = Int((share * Double(times.count)).rounded(.up))
        return Int(times.sorted()[max(rank, 1) - 1].rounded())
    }

    /// The `mtr.editor.closed` attributes.
    public func closedAttributes(_ outcome: EditorOutcome, now: Date = Date()) -> [TelemetryAttribute: TelemetryValue] {
        lock.withLock {
            var a: [TelemetryAttribute: TelemetryValue] = [
                .editorOutcome: .token(outcome),
                .editorOpenSeconds: .token(SecondsBucket(seconds: now.timeIntervalSince(openedAt))),
                .editorShortcutCount: .int(Telemetry.count(shortcuts)),
                .editorUndoCount: .int(Telemetry.count(undos)),
            ]
            for (k, n) in picks { a[k] = .int(Telemetry.count(n)) }
            a[.editorKeyCount] = .int(Telemetry.count(keyTimes.count))
            a[.editorKeyP50Ms] = Self.percentile(0.5, of: keyTimes).map { .int($0) }
            a[.editorKeyP95Ms] = Self.percentile(0.95, of: keyTimes).map { .int($0) }
            a[.editorKeyMaxMs] = Self.percentile(1, of: keyTimes).map { .int($0) }
            a[.editorPickP50Ms] = Self.percentile(0.5, of: pickTimes).map { .int($0) }
            a[.editorPickMaxMs] = Self.percentile(1, of: pickTimes).map { .int($0) }
            a[.editorFreezeCount] = .int(Telemetry.count(freezes))
            if freezes > 0 { a[.editorFreezeMaxMs] = .int(Int(longestFreeze.rounded())) }
            return a
        }
    }

    public func closed(_ outcome: EditorOutcome) {
        Telemetry.record(.editorClosed, attributes: closedAttributes(outcome))
    }
}

public extension TelemetryAttribute {
    static let palettePicksPrefix = "mtr.palette.picks."

    /// The picks attribute of a palette ID, `small_bar` or `tabbed_bar`; nil for anything else,
    /// so only the catalogue's IDs can go out.
    static func palettePicks(for id: String) -> TelemetryAttribute? {
        TelemetryAttribute(rawValue: palettePicksPrefix + id)
    }

    var isPalettePicks: Bool { rawValue.hasPrefix(Self.palettePicksPrefix) }
}
