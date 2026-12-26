// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

// Lifecycle, permission, hot key and error events (#318): installs, updates, launches, daily
// active use, the Accessibility path, and failures outside a flow. Each one is also a `Diag`
// line, so the local file has it with no consent; telemetry goes through the gate.

/// What happened to the Accessibility permission.
public enum AXChange: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    /// Its state at launch (`mtr.ax.granted`).
    case launchState = "launch_state"
    /// The app showed its "needs Accessibility" alert.
    case alertShown = "alert_shown"
    /// The user chose Open System Settings.
    case settingsOpened = "settings_opened"
    /// It was missing earlier in this run and is granted now.
    case grantedLater = "granted_later"
}

/// What made the app ask for Accessibility.
public enum AXTrigger: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case hotkey, commit
}

/// How long after the alert the permission came, as a range of minutes.
public enum MinutesBucket: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case under1 = "lt_1", under5 = "1_5", under30 = "5_30", under120 = "30_120", over120 = "ge_120"

    public init(minutes: Double) {
        switch minutes {
        case ..<1: self = .under1
        case ..<5: self = .under5
        case ..<30: self = .under30
        case ..<120: self = .under120
        default: self = .over120
        }
    }
}

/// Where an error outside a flow came from.
public enum ErrorSource: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case hotkey, keyhold, editor, app
}

/// How bad an error outside a flow is.
public enum Severity: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case error, fault
}

/// Records the lifecycle events. `record` is `Telemetry.record` (tests capture it); `now` the
/// clock; `defaults` keeps the last version, the last active day and the error limiter.
public final class Lifecycle: @unchecked Sendable {
    public typealias Recorder = @Sendable (TelemetryEvent, [TelemetryAttribute: TelemetryValue]) -> Void

    public static let lastVersionKey = "MTRLastLaunchVersion"
    public static let lastActiveDayKey = "MTRLastActiveDay"
    public static let errorLimiterKey = "MTRErrorReportDays"
    /// The limiter keeps at most this many (code, source) entries.
    public static let limiterCap = 100

    /// The app's recorder.
    nonisolated(unsafe) public static var shared = Lifecycle()

    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private let record: Recorder
    private let lock = NSLock()
    // Under `lock`.
    private var axMissingSince: Date?
    private var lastTrigger: AXTrigger?

    public init(defaults: UserDefaults = .standard, now: @escaping @Sendable () -> Date = { Date() },
                record: @escaping Recorder = { Telemetry.record($0, attributes: $1) }) {
        self.defaults = defaults
        self.now = now
        self.record = record
    }

    /// "2026-12-21": the UTC day of `date`.
    static func utcDay(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    // MARK: Launch

    /// At launch: install (no version stored before) or update (another version stored), then
    /// the launch itself, the Accessibility state, and the day's first activity.
    public func launch(version: String, launchMs: Int, axGranted: Bool, pages: PagesAccess? = nil, hotkeyOK: Bool,
                       fastInsert: Bool) {
        let previous = defaults.string(forKey: Self.lastVersionKey)
        if previous == nil {
            Diag.log(.app, .notice, "first launch")
            record(.appInstall, [:])
        } else if previous != version {
            Diag.log(.app, .notice, "first launch after an update")
            var a: [TelemetryAttribute: TelemetryValue] = [:]
            if let v = previous.flatMap(AppVersion.init) { a[.updateFromVersion] = .version(v) }
            record(.appUpdate, a)
        }
        defaults.set(version, forKey: Self.lastVersionKey)
        record(.appLaunch, [.launchMs: .int(launchMs), .axGranted: .bool(axGranted), .hotkeyOK: .bool(hotkeyOK),
                            .fastInsert: .bool(fastInsert)])
        permission(.launchState, granted: axGranted, pages: pages)
        activeDay()
    }

    /// The first event of each UTC day: at launch, and from a timer while the app runs for days.
    public func activeDay() {
        let today = Self.utcDay(now())
        let first = lock.withLock { () -> Bool in
            guard defaults.string(forKey: Self.lastActiveDayKey) != today else { return false }
            defaults.set(today, forKey: Self.lastActiveDayKey)
            return true
        }
        if first { record(.appActiveDay, [:]) }
    }

    /// The running copy got a second copy's hand-over.
    public func secondInstance() {
        Diag.log(.app, .notice, "a second copy handed over")
        record(.appSecondInstance, [:])
    }

    // MARK: Accessibility

    /// The app showed its Accessibility alert (from Cmd+E or a commit).
    public func axAlertShown(trigger: AXTrigger, pages: PagesAccess? = nil) {
        lock.withLock {
            lastTrigger = trigger
            if axMissingSince == nil { axMissingSince = now() }
        }
        permission(.alertShown, granted: false, trigger: trigger, pages: pages)
    }

    /// The user chose Open System Settings in that alert.
    public func axSettingsOpened() {
        permission(.settingsOpened, granted: false, trigger: lock.withLock { lastTrigger })
    }

    /// At each app activation: when the permission was missing in this run and is there now,
    /// `granted_later` with how long it took since it was first missing.
    public func axChecked(granted: Bool) {
        let since = lock.withLock { () -> Date? in
            if !granted {
                if axMissingSince == nil { axMissingSince = now() }
                return nil
            }
            defer { axMissingSince = nil }
            return axMissingSince
        }
        guard granted, let since else { return }
        let minutes = now().timeIntervalSince(since) / 60
        var a: [TelemetryAttribute: TelemetryValue] = [.axChange: .token(AXChange.grantedLater), .axGranted: .bool(true),
                                                       .axGrantedAfter: .token(MinutesBucket(minutes: minutes))]
        if let t = lock.withLock({ lastTrigger }) { a[.axTrigger] = .token(t) }
        Diag.log(.app, .notice, "Accessibility granted later", fields: ["after": .token(MinutesBucket(minutes: minutes))])
        record(.permissionAX, a)
    }

    private func permission(_ change: AXChange, granted: Bool, trigger: AXTrigger? = nil, pages: PagesAccess? = nil) {
        if change == .launchState, !granted { lock.withLock { if axMissingSince == nil { axMissingSince = now() } } }
        var a: [TelemetryAttribute: TelemetryValue] = [.axChange: .token(change), .axGranted: .bool(granted)]
        if let trigger { a[.axTrigger] = .token(trigger) }
        if let pages { a[.axPages] = .token(pages) }
        record(.permissionAX, a)
    }

    // MARK: Failures outside a flow

    /// Cmd+E could not be registered (another app holds it), with the Carbon status.
    public func hotkeyRegisterFailed(osStatus: Int) {
        Diag.log(.hotkey, .error, "hot key registration failed", fields: ["status": .int(osStatus)])
        record(.hotkeyRegisterFailed, [.osStatus: .int(osStatus)])
        error(.hotKeyRegistration, source: .hotkey)
    }

    /// The keyboard event tap could not be made: the key hold cannot keep keys.
    public func tapUnavailable() {
        Diag.log(.keyhold, .fault, "event tap unavailable")
        record(.keyholdTapUnavailable, [:])
        error(.eventTapUnavailable, source: .keyhold, severity: .fault)
    }

    /// `mtr.error` for an error outside a flow: once per (code, source) per install per UTC
    /// day. The code and its number only; never the error's text. Logged every time.
    public func error(_ code: DiagCode, source: ErrorSource, severity: Severity = .error) {
        Diag.log(.app, severity == .fault ? .fault : .error, "error outside a flow (\(code.reference))",
                 fields: ["code": .token(code), "source": .token(source)])
        guard firstToday(code, source) else { return }
        record(.error, [.errorType: .token(code), .errorCode: .token(code), .errorNumber: .int(code.number),
                        .errorSource: .token(source), .severity: .token(severity)])
    }

    /// True the first time (code, source) is seen on this UTC day; keeps at most `limiterCap`.
    private func firstToday(_ code: DiagCode, _ source: ErrorSource) -> Bool {
        let key = "\(code.rawValue)|\(source.rawValue)"
        let today = Self.utcDay(now())
        return lock.withLock {
            var days = defaults.dictionary(forKey: Self.errorLimiterKey) as? [String: String] ?? [:]
            guard days[key] != today else { return false }
            days[key] = today
            if days.count > Self.limiterCap {
                // The oldest days go first.
                for k in days.sorted(by: { $0.value < $1.value }).prefix(days.count - Self.limiterCap).map(\.key) {
                    days[k] = nil
                }
            }
            defaults.set(days, forKey: Self.errorLimiterKey)
            return true
        }
    }
}
