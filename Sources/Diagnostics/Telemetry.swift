// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import os

// The telemetry schema (#313): closed event names, closed attribute keys, and values that
// cannot hold free text. A value is a number, a flag, one of our own enum tokens, an app
// version or crash frames: never a `String`, `Data`, `URL` or `Error`, so no equation,
// document name, clipboard text, key or path can go out. Recording does no I/O; the sink
// (none by default) decides what happens next.

/// The event names. Later issues (#318-#324) add the events they record.
public enum TelemetryEvent: String, CaseIterable, Sendable {
    case appInstall = "mtr.app.install"
    case appUpdate = "mtr.app.update"
    case appLaunch = "mtr.app.launch"
    case appActiveDay = "mtr.app.active_day"
    /// A second copy of the app handed over to this one (#318).
    case appSecondInstance = "mtr.app.second_instance"
    /// The Accessibility permission: its state, the alert, Settings, granted later (#318).
    case permissionAX = "mtr.permission.ax"
    /// Cmd+E could not be registered (#318).
    case hotkeyRegisterFailed = "mtr.hotkey.register_failed"
    /// The keyboard event tap could not be made (#318).
    case keyholdTapUnavailable = "mtr.keyhold.tap_unavailable"
    /// An editor window closed: its outcome, open time and feature counts (#322).
    case editorClosed = "mtr.editor.closed"
    /// Edit > Copy or Copy as LaTeX / MathML (#322).
    case exportCopied = "mtr.export.copied"
    /// A counted preference changed (#322).
    case prefsChanged = "mtr.prefs.changed"
    case error = "mtr.error"
    case crash = "mtr.crash"
    case hang = "mtr.hang"
    case stall = "mtr.stall"
    /// The daily MetricKit metrics: launch time and hangs (#323).
    case dailyMetrics = "mtr.daily_metrics"
    /// Events the exporter dropped (its memory was full), with `mtr.count`.
    case telemetryDropped = "mtr.telemetry.dropped"
    /// The user turned telemetry on again in Privacy settings (a no sends nothing, #316).
    case telemetryEnabled = "mtr.telemetry.enabled"
}

/// The attribute keys: ours under `mtr.`, and standard OpenTelemetry ones.
public enum TelemetryAttribute: String, CaseIterable, Sendable {
    // OpenTelemetry
    case errorType = "error.type"
    // Ours
    // Crashes and hangs from MetricKit (#323): numbers, a version, a hash and our frames.
    case crashExceptionType = "mtr.crash.exception_type"
    case crashExceptionCode = "mtr.crash.exception_code"
    case crashSignal = "mtr.crash.signal"
    case crashAppVersion = "mtr.crash.app_version"
    case hangMs = "mtr.hang.ms"
    case stackHash = "mtr.stack.hash"
    case stackTopFrames = "mtr.stack.top_frames"
    // The daily metrics (#323).
    case dailyLaunchMs = "mtr.daily.launch_ms"
    case dailyHangCount = "mtr.daily.hang_count"
    case dailyAppVersion = "mtr.daily.app_version"
    case errorCode = "mtr.error.code"
    case errorNumber = "mtr.error.number"
    case errorUserFixable = "mtr.error.user_fixable"
    case outcome = "mtr.outcome"
    case flow = "mtr.flow"
    case step = "mtr.step"
    case axStep = "mtr.ax.step"
    case axError = "mtr.ax.error"
    case durationBucket = "mtr.duration.bucket"
    case durationMs = "mtr.duration.ms"
    case count = "mtr.count"
    case sizeClass = "mtr.size.class"
    case openSource = "mtr.open.source"
    // The open (#319).
    case openMode = "mtr.open.mode"
    case openRefusedReason = "mtr.open.refused_reason"
    case openKeysReplayed = "mtr.open.keys_replayed"
    case appActive = "mtr.app.active"
    case pagesVersion = "mtr.pages.version"
    case pagesVariant = "mtr.pages.variant"
    case selectionState = "mtr.selection.state"
    // Close and Return, Update, remove (#320).
    case commitKind = "mtr.commit.kind"
    case commitTarget = "mtr.commit.target"
    case commitPasted = "mtr.commit.pasted"
    case baselinePath = "mtr.baseline.path"
    case pagesRelaunched = "mtr.pages.relaunched"
    case selectionUnknown = "mtr.selection.unknown"
    case fastInsert = "mtr.fast_insert"
    case axGranted = "mtr.ax.granted"
    // Why Pages gave no answer (#665).
    case axPages = "mtr.ax.pages"
    case selectionReadStage = "mtr.selection.read_stage"
    case selectionReadError = "mtr.selection.read_error"
    case selectionReadFailures = "mtr.selection.read_failures"
    case selectionReadMaxMs = "mtr.selection.read_max_ms"
    case mouseSource = "mtr.mouse.source"
    case mousePressAfterMs = "mtr.mouse.press_after_ms"
    case pagesUILanguage = "mtr.pages.ui_language"
    case equationSize = "mtr.equation.size"
    case keyholdKept = "mtr.keyhold.kept"
    case keyholdDroppedShortcuts = "mtr.keyhold.dropped_shortcuts"
    case activationAXFrontmostOK = "mtr.activation.ax_frontmost_ok"
    case menuLookupFailed = "mtr.menu_lookup.failed"
    case frontApp = "mtr.front_app"
    // Editor feature use (#322).
    case editorOutcome = "mtr.editor.outcome"
    case editorOpenSeconds = "mtr.editor.open_seconds"
    case editorShortcutCount = "mtr.editor.shortcut_count"
    case editorUndoCount = "mtr.editor.undo_count"
    // How fast the editor answers: a summary for each window, never a key, an item or a place.
    case editorKeyCount = "mtr.editor.key_count"
    case editorKeySlowCount = "mtr.editor.key_slow_count"
    case editorKeyP50Ms = "mtr.editor.key_p50_ms"
    case editorKeyP95Ms = "mtr.editor.key_p95_ms"
    case editorKeyMaxMs = "mtr.editor.key_max_ms"
    case editorPickCount = "mtr.editor.pick_count"
    case editorPickSlowCount = "mtr.editor.pick_slow_count"
    case editorPickP50Ms = "mtr.editor.pick_p50_ms"
    case editorPickP95Ms = "mtr.editor.pick_p95_ms"
    case editorPickMaxMs = "mtr.editor.pick_max_ms"
    case editorPointerCount = "mtr.editor.pointer_count"
    case editorPointerSlowCount = "mtr.editor.pointer_slow_count"
    case editorPointerP50Ms = "mtr.editor.pointer_p50_ms"
    case editorPointerP95Ms = "mtr.editor.pointer_p95_ms"
    case editorPointerMaxMs = "mtr.editor.pointer_max_ms"
    case editorPanelCount = "mtr.editor.panel_count"
    case editorPanelSlowCount = "mtr.editor.panel_slow_count"
    case editorPanelP50Ms = "mtr.editor.panel_p50_ms"
    case editorPanelP95Ms = "mtr.editor.panel_p95_ms"
    case editorPanelMaxMs = "mtr.editor.panel_max_ms"
    case editorKeyFirstMs = "mtr.editor.key_first_ms"
    case editorLayoutP95Ms = "mtr.editor.layout_p95_ms"
    case editorLayoutMaxMs = "mtr.editor.layout_max_ms"
    case editorDrawP95Ms = "mtr.editor.draw_p95_ms"
    case editorDrawMaxMs = "mtr.editor.draw_max_ms"
    case editorReadyMs = "mtr.editor.ready_ms"
    case editorSlowPassCount = "mtr.editor.slow_pass_count"
    case editorFreezeCount = "mtr.editor.freeze_count"
    case editorFreezeMaxMs = "mtr.editor.freeze_max_ms"
    case editorFreezeCause = "mtr.editor.freeze_max_cause"
    case appUptime = "mtr.app.uptime"
    // The parts of an open that worked, and the wait before a commit.
    case openQueueMs = "mtr.open.queue_ms"
    case openReadMs = "mtr.open.read_ms"
    case openWindowMs = "mtr.open.window_ms"
    case openKeyboardMs = "mtr.open.keyboard_ms"
    case commitWaitMs = "mtr.commit.wait_ms"
    case commitPictureMs = "mtr.commit.picture_ms"
    case exportFormat = "mtr.export.format"
    case prefsKey = "mtr.prefs.key"
    case prefsValue = "mtr.prefs.value"
    /// Picks per palette (the catalogue's IDs), the small bar and the tabbed bar.
    case picksRelational = "mtr.palette.picks.relational"
    case picksSpaces = "mtr.palette.picks.spaces"
    case picksEmbellishments = "mtr.palette.picks.embellishments"
    case picksOperators = "mtr.palette.picks.operators"
    case picksArrows = "mtr.palette.picks.arrows"
    case picksLogical = "mtr.palette.picks.logical"
    case picksSetTheory = "mtr.palette.picks.setTheory"
    case picksMiscellaneous = "mtr.palette.picks.miscellaneous"
    case picksGreekLower = "mtr.palette.picks.greekLower"
    case picksGreekUpper = "mtr.palette.picks.greekUpper"
    case picksFences = "mtr.palette.picks.fences"
    case picksFractions = "mtr.palette.picks.fractions"
    case picksScripts = "mtr.palette.picks.scripts"
    case picksSums = "mtr.palette.picks.sums"
    case picksIntegrals = "mtr.palette.picks.integrals"
    case picksBars = "mtr.palette.picks.bars"
    case picksLabeledArrows = "mtr.palette.picks.labeledArrows"
    case picksProducts = "mtr.palette.picks.products"
    case picksMatrices = "mtr.palette.picks.matrices"
    case picksBoxes = "mtr.palette.picks.boxes"
    case picksSmallBar = "mtr.palette.picks.small_bar"
    case picksTabbedBar = "mtr.palette.picks.tabbed_bar"
    // Lifecycle, permission and errors outside a flow (#318).
    case updateFromVersion = "mtr.update.from_version"
    case launchMs = "mtr.launch.ms"
    case hotkeyOK = "mtr.hotkey.ok"
    case axChange = "mtr.ax.change"
    case axTrigger = "mtr.ax.trigger"
    case axGrantedAfter = "mtr.ax.granted_after"
    case osStatus = "mtr.os_status"
    case errorSource = "mtr.error.source"
    case severity = "mtr.severity"
    case frames = "mtr.crash.frames"
    // The native insert and the alerts (#321).
    case nativeUnsupportedCount = "mtr.native.unsupported_count"
    case channel = "mtr.channel"
    case alertShown = "mtr.alert.shown"
    case alertDeferred = "mtr.alert.deferred"
    case alertAction = "mtr.alert.action"
    /// A main-thread stall's length, as a `DurationBucket` (#324).
    case stallMs = "mtr.stall.ms"
    /// The flow phase during a stall, a `FlowPhase` (#324).
    case stallPhase = "mtr.stall.phase"
}

/// A token: one of our own enums with `String` raw values (`DiagCode`, `FlowOutcome`,
/// `OpenSource`, ...). A `String` itself is not one.
public protocol TelemetryToken: RawRepresentable, Sendable where RawValue == String {}

extension DiagCode: TelemetryToken {}
extension FlowOutcome: TelemetryToken {}
extension SpanName: TelemetryToken {}
extension FlowStep: TelemetryToken {}
extension FrontApp: TelemetryToken {}

/// How the editor was opened.
public enum OpenSource: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case hotKey = "hot_key"
    case statusMenu = "status_menu"
    case reopen
    /// The `MTROpenEditorAtLaunch` test hook (#25).
    case launchHook = "launch_hook"
}

/// An app version: numbers only.
public struct AppVersion: Sendable, Equatable, CustomStringConvertible {
    public let major: Int, minor: Int, patch: Int
    public init(major: Int, minor: Int, patch: Int) { (self.major, self.minor, self.patch) = (major, minor, patch) }
    /// "1.2.3" (missing parts are 0); nil for anything else.
    public init?(_ s: String) {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...3).contains(parts.count), parts.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
        let n = parts.map { $0! } + [0, 0]
        (major, minor, patch) = (n[0], n[1], n[2])
    }
    public var description: String { "\(major).\(minor).\(patch)" }
}

/// A stack's identity (#323): the first 16 hex characters of the SHA-256 of our frames, so
/// the same crash groups together. Only lowercase hex: no text can hide in it.
public struct StackHash: Sendable, Hashable, TelemetryToken {
    public let rawValue: String
    public init?(rawValue: String) {
        guard rawValue.count == 16, rawValue.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return nil }
        self.rawValue = rawValue
    }
}

/// One frame of a crash or hang stack: which loaded image (its build UUID) and the offset
/// in it. No symbol names, no paths.
public struct FrameRef: Sendable, Equatable {
    public let image: UUID
    public let offset: UInt64
    public init(image: UUID, offset: UInt64) { (self.image, self.offset) = (image, offset) }
}

/// An attribute value. There is no case for free text:
///
/// ```swift
/// let ok: TelemetryValue = .token(DiagCode.noCopyAnswer)
/// let no: TelemetryValue = .string("x")      // does not compile: no such case
/// let no2: TelemetryValue = .token("x")      // does not compile: String is not a TelemetryToken
/// ```
public enum TelemetryValue: Sendable {
    case int(Int)
    case double(Double)
    case bool(Bool)
    case token(any TelemetryToken)
    case version(AppVersion)
    case frames([FrameRef])
}

extension TelemetryValue: Equatable {
    public static func == (a: TelemetryValue, b: TelemetryValue) -> Bool {
        switch (a, b) {
        case let (.int(x), .int(y)): x == y
        case let (.double(x), .double(y)): x == y
        case let (.bool(x), .bool(y)): x == y
        case let (.token(x), .token(y)): type(of: x) == type(of: y) && x.rawValue == y.rawValue
        case let (.version(x), .version(y)): x == y
        case let (.frames(x), .frames(y)): x == y
        default: false
        }
    }
}

/// One recorded event.
public struct TelemetryRecord: Sendable, Equatable {
    public let event: TelemetryEvent
    public let attributes: [TelemetryAttribute: TelemetryValue]
    public let time: Date

    public init(event: TelemetryEvent, attributes: [TelemetryAttribute: TelemetryValue], time: Date) {
        (self.event, self.attributes, self.time) = (event, attributes, time)
    }
}

/// Where events and ended spans go: the exporter (#315), or nothing. A class: it has state.
public protocol TelemetrySink: AnyObject, FlowSink {
    /// False: `record` drops events at once (no buffering, nothing kept).
    var isEnabled: Bool { get }
    func deliver(_ records: [TelemetryRecord])
}

/// The default: nothing is kept, nothing goes anywhere.
public final class NoopSink: TelemetrySink, @unchecked Sendable {
    public init() {}
    public var isEnabled: Bool { false }
    public func deliver(_ records: [TelemetryRecord]) {}
    public func record(_ span: SpanRecord) {}
}

public enum Telemetry {
    private struct Pending: @unchecked Sendable {
        var items: [(sink: any TelemetrySink, record: TelemetryRecord)] = []
        var scheduled = false
    }
    private static let pending = OSAllocatedUnfairLock(initialState: Pending())
    private static let queue = DispatchQueue(label: "telemetry.deliver", qos: .utility)
    /// At most this many events wait for the sink; older ones are dropped.
    static let pendingLimit = 1_000

    private static let sinkLock = OSAllocatedUnfairLock<any TelemetrySink>(initialState: NoopSink())
    /// Events and ended spans go here (`NoopSink` until the app installs one, #314).
    public static var sink: any TelemetrySink {
        get { sinkLock.withLock { $0 } }
        set {
            sinkLock.withLock { $0 = newValue }
            Flow.sink = newValue
        }
    }
    /// A sink for the events recorded in this task (tests).
    @TaskLocal public static var sinkOverride: (any TelemetrySink)?

    /// Records `event`: appends it and returns at once. Delivery to the sink runs on a
    /// queue of its own.
    public nonisolated static func record(_ event: TelemetryEvent,
                                          _ attributes: KeyValuePairs<TelemetryAttribute, TelemetryValue> = [:]) {
        let sink = sinkOverride ?? self.sink
        guard sink.isEnabled else { return }
        let r = TelemetryRecord(event: event, attributes: Dictionary(attributes.map { ($0.key, $0.value) },
                                                                     uniquingKeysWith: { _, last in last }),
                                time: Date())
        enqueue(r, to: sink)
    }

    private static func enqueue(_ r: TelemetryRecord, to sink: any TelemetrySink) {
        let schedule = pending.withLock { p -> Bool in
            p.items.append((sink, r))
            if p.items.count > pendingLimit { p.items.removeFirst(p.items.count - pendingLimit) }
            defer { p.scheduled = true }
            return !p.scheduled
        }
        if schedule { queue.async { deliverPending() } }
    }

    /// Records `event` with attributes built at run time (crash reports, #323).
    public nonisolated static func record(_ event: TelemetryEvent, attributes: [TelemetryAttribute: TelemetryValue]) {
        let sink = sinkOverride ?? self.sink
        guard sink.isEnabled else { return }
        enqueue(TelemetryRecord(event: event, attributes: attributes, time: Date()), to: sink)
    }

    /// Waits until the events recorded so far are with their sinks (tests, quit).
    public static func flush() { queue.sync { deliverPending() } }

    private static func deliverPending() {
        let items = pending.withLock { p in
            defer { p.items = []; p.scheduled = false }
            return p.items
        }
        var bySink: [ObjectIdentifier: (any TelemetrySink, [TelemetryRecord])] = [:]
        var order: [ObjectIdentifier] = []
        for (s, r) in items {
            let key = ObjectIdentifier(s)
            if bySink[key] == nil { bySink[key] = (s, []); order.append(key) }
            bySink[key]!.1.append(r)
        }
        for key in order { if let (s, rs) = bySink[key] { s.deliver(rs) } }
    }

    // MARK: Buckets: a range, never the exact value.

    /// A count, capped at 50.
    public static func count(_ n: Int) -> Int { min(max(n, 0), 50) }
}

/// A duration as a range of milliseconds.
public enum DurationBucket: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case under50 = "lt_50", under100 = "50_100", under250 = "100_250", under500 = "250_500"
    case under1000 = "500_1000", under2500 = "1000_2500", under5000 = "2500_5000"
    case under10000 = "5000_10000", over10000 = "ge_10000"

    /// The upper edges in ms.
    public static let edges = [50, 100, 250, 500, 1_000, 2_500, 5_000, 10_000]

    public init(ms: Double) {
        let i = Self.edges.firstIndex { ms < Double($0) } ?? Self.edges.count
        self = Self.allCases[i]
    }
}

/// A size as a class: xs, s, m, l (an equation's items, a selection's characters).
public enum SizeClass: String, CaseIterable, Sendable, TelemetryToken {
    case xs, s, m, l

    public init(_ n: Int) {
        switch n {
        case ..<4: self = .xs
        case ..<16: self = .s
        case ..<51: self = .m
        default: self = .l
        }
    }
}
