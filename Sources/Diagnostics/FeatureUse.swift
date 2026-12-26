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

/// What a user does in the editor, as a kind.
public enum EditorInput: String, CaseIterable, Sendable {
    case key
    /// A pick from the toolbar, or a menu command.
    case pick
    /// A click or a step of a drag in the equation.
    case pointer
    /// A palette, a tab or a dialog opens.
    case panel
}

/// The work for one change of the equation.
public enum EditorStage: Sendable { case layout, draw }

/// What kept the main thread busy.
public enum EditorWork: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case key, pick, pointer, panel
    /// File > Update runs with the editor open.
    case commit
    /// Anything else: scroll, resize, hover, a timer.
    case other

    public init(_ input: EditorInput) {
        switch input {
        case .key: self = .key
        case .pick: self = .pick
        case .pointer: self = .pointer
        case .panel: self = .panel
        }
    }
}

/// How long the app has run, as a range of hours.
public enum HoursBucket: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case under1 = "lt_1", under8 = "1_8", under24 = "8_24", over24 = "ge_24"

    public init(hours: Double) {
        switch hours {
        case ..<1: self = .under1
        case ..<8: self = .under8
        case ..<24: self = .under24
        default: self = .over24
        }
    }
}

public enum AppUptime {
    /// Since the process started; 0 when macOS does not say.
    public static func seconds() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return 0 }
        let start = info.kp_proc.p_starttime
        return max(0, Date().timeIntervalSince1970 - Double(start.tv_sec) - Double(start.tv_usec) / 1_000_000)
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
    private var inputTimes: [EditorInput: Times] = [:]
    private var workTimes: [EditorStage: Times] = [:]
    private var slowPasses = 0
    private var freezes = 0
    private var longestFreeze: (ms: Double, cause: EditorWork)?
    private var readyMs: Double?

    /// The times of one kind. The slowest is of all, the percentiles are of the first 5,000.
    private struct Times {
        var kept: [Double] = [], longest = 0.0, count = 0, slow = 0
        mutating func add(_ ms: Double) {
            count += 1
            longest = max(longest, ms)
            // Of the counted ones only, so that slow / count stays a true share.
            if ms > EditorUsage.slowMs, count <= EditorUsage.mostInputs { slow += 1 }
            if kept.count < 5_000 { kept.append(ms) }
        }
    }

    /// An answer slower than this is slow (three frames of a 60 Hz screen).
    public static let slowMs = 50.0
    /// A main thread busy for this long is a freeze; for two frames, a slow pass.
    public static let freezeMs = 100.0, slowPassMs = 33.0
    /// The counts of inputs go out up to this: the slow part of all needs them.
    static let mostInputs = 1_000

    public init(openedAt: Date = Date()) { self.openedAt = openedAt }

    /// A pick from a palette, the small bar or the tabbed bar: `source` is a
    /// `mtr.palette.picks.*` attribute (`TelemetryAttribute.palettePicks(for:)`).
    public func pick(_ source: TelemetryAttribute) {
        guard source.isPalettePicks else { return }
        lock.withLock { picks[source, default: 0] += 1 }
    }

    public func shortcut() { lock.withLock { shortcuts += 1 } }
    public func undo() { lock.withLock { undos += 1 } }

    /// The time from an input to the end of the drawing that shows it.
    public func shown(_ input: EditorInput, ms: Double) { lock.withLock { inputTimes[input, default: Times()].add(ms) } }
    /// A part of the work for one change of the equation.
    public func worked(_ stage: EditorStage, ms: Double) { lock.withLock { workTimes[stage, default: Times()].add(ms) } }
    /// The first complete picture, since the window got the keyboard.
    public func ready(ms: Double) { lock.withLock { readyMs = ms } }
    /// The main thread was busy without a break.
    public func busy(ms: Double, cause: EditorWork) {
        guard ms > Self.slowPassMs else { return }
        lock.withLock {
            guard ms > Self.freezeMs else { slowPasses += 1; return }
            freezes += 1
            if ms > longestFreeze?.ms ?? 0 { longestFreeze = (ms, cause) }
        }
    }

    /// The value that `share` of the times do not go over (nearest rank).
    static func percentile(_ share: Double, of times: [Double]) -> Double? {
        guard !times.isEmpty else { return nil }
        let rank = Int((share * Double(times.count)).rounded(.up))
        return times.sorted()[max(rank, 1) - 1]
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
            func ms(_ v: Double) -> TelemetryValue { .int(max(0, Int(v.rounded()))) }
            for input in EditorInput.allCases {
                let times = inputTimes[input] ?? Times()
                a[.editor(input, "count")] = .int(min(times.count, Self.mostInputs))
                guard times.count > 0 else { continue }
                a[.editor(input, "slow_count")] = .int(times.slow)
                a[.editor(input, "p50_ms")] = Self.percentile(0.5, of: times.kept).map(ms)
                a[.editor(input, "p95_ms")] = Self.percentile(0.95, of: times.kept).map(ms)
                a[.editor(input, "max_ms")] = ms(times.longest)
            }
            a[.editorKeyFirstMs] = inputTimes[.key]?.kept.first.map(ms)
            a[.editorLayoutP95Ms] = Self.percentile(0.95, of: workTimes[.layout]?.kept ?? []).map(ms)
            a[.editorLayoutMaxMs] = (workTimes[.layout]?.longest).map(ms)
            a[.editorDrawP95Ms] = Self.percentile(0.95, of: workTimes[.draw]?.kept ?? []).map(ms)
            a[.editorDrawMaxMs] = (workTimes[.draw]?.longest).map(ms)
            a[.editorReadyMs] = readyMs.map(ms)
            a[.editorSlowPassCount] = .int(min(slowPasses, Self.mostInputs))
            a[.editorFreezeCount] = .int(Telemetry.count(freezes))
            if let longestFreeze {
                a[.editorFreezeMaxMs] = ms(longestFreeze.ms)
                a[.editorFreezeCause] = .token(longestFreeze.cause)
            }
            a[.appUptime] = .token(HoursBucket(hours: AppUptime.seconds() / 3_600))
            return a
        }
    }

    /// `items`: of the equation, sent as a size class only.
    public func closed(_ outcome: EditorOutcome, items: Int) {
        var a = closedAttributes(outcome)
        a[.equationSize] = .token(SizeClass(items))
        Telemetry.record(.editorClosed, attributes: a)
    }
}

public extension TelemetryAttribute {
    static let palettePicksPrefix = "mtr.palette.picks."

    /// The picks attribute of a palette ID, `small_bar` or `tabbed_bar`; nil for anything else,
    /// so only the catalogue's IDs can go out.
    static func palettePicks(for id: String) -> TelemetryAttribute? {
        TelemetryAttribute(rawValue: palettePicksPrefix + id)
    }

    /// `mtr.editor.<input>_<stat>`; the names are all in the list of attributes (tested).
    static func editor(_ input: EditorInput, _ stat: String) -> TelemetryAttribute {
        TelemetryAttribute(rawValue: "mtr.editor.\(input.rawValue)_\(stat)")!
    }

    var isPalettePicks: Bool { rawValue.hasPrefix(Self.palettePicksPrefix) }
}
