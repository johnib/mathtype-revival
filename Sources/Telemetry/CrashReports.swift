// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CryptoKit
import Diagnostics
import Foundation
import MetricKit

/// Crash and hang reports from MetricKit (#323): an `MXDiagnosticPayload`, or on macOS 27 and later a
/// `DiagnosticReport`. The two have different JSON. Each payload is kept locally (the last 20,
/// for Copy Diagnostics); each crash or hang becomes `mtr.crash` / `mtr.hang` with numbers,
/// the app version, a stack hash and up to 12 frames of our binary (image UUID and offset,
/// the `<image>+0x<offset>` form scripts/symbolicate.sh reads). Messages, format strings,
/// arguments, termination reasons, the region, the pid, paths and other binaries' frames are
/// dropped. The events go through `Telemetry.record`, so the send gate decides.
public enum CrashReports {
    public static let keepLimit = 20
    public static let topFrames = 12
    /// Hidden default: a dev build crashes on purpose once, to test the report (#323).
    public static let debugCrashKey = "MTRDebugCrash"

    /// What a diagnostic holds that may go out, before it is reduced to our frames.
    struct RawDiagnostic: Sendable, Equatable {
        enum Kind: Sendable { case crash, hang }
        var kind: Kind
        var exceptionType: Int?
        var exceptionCode: Int?
        var signal: Int?
        var hangMs: Int?
        var appVersion: String?
        /// The attributed thread's frames, top first: binary name, UUID and offset.
        var frames: [(name: String?, uuid: UUID?, offset: UInt64?)]

        static func == (a: RawDiagnostic, b: RawDiagnostic) -> Bool {
            a.kind == b.kind && a.exceptionType == b.exceptionType && a.exceptionCode == b.exceptionCode
                && a.signal == b.signal && a.hangMs == b.hangMs && a.appVersion == b.appVersion
                && a.frames.map { "\($0.name ?? "")|\($0.uuid?.uuidString ?? "")|\($0.offset ?? 0)" }
                == b.frames.map { "\($0.name ?? "")|\($0.uuid?.uuidString ?? "")|\($0.offset ?? 0)" }
        }
    }

    /// The executable's name, as MetricKit names our binary.
    public static var ourImages: Set<String> {
        [Bundle.main.executableURL?.lastPathComponent ?? ProcessInfo.processInfo.processName]
    }

    /// `Application Support/<bundle-id>/Diagnostics/metrickit`.
    public static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "\(Bundle.main.bundleIdentifier ?? "dev.local.mathtyperevival")/Diagnostics/metrickit")
    }

    // MARK: Reading

    /// The crash and hang diagnostics of an `MXDiagnosticPayload.jsonRepresentation()`.
    static func diagnostics(fromPayloadJSON data: Data) -> [RawDiagnostic] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        func list(_ key: String) -> [[String: Any]] { root[key] as? [[String: Any]] ?? [] }
        return list("crashDiagnostics").map { raw(.crash, $0) } + list("hangDiagnostics").map { raw(.hang, $0) }
    }

    private static func raw(_ kind: RawDiagnostic.Kind, _ d: [String: Any]) -> RawDiagnostic {
        let meta = d["diagnosticMetaData"] as? [String: Any] ?? [:]
        func int(_ key: String) -> Int? { (meta[key] as? NSNumber)?.intValue }
        return RawDiagnostic(kind: kind, exceptionType: int("exceptionType"), exceptionCode: int("exceptionCode"),
                             signal: int("signal"), hangMs: (meta["hangDuration"] as? String).flatMap(milliseconds),
                             appVersion: meta["appVersion"] as? String,
                             frames: frames(d["callStackTree"] as? [String: Any] ?? [:]))
    }

    /// The attributed thread (else the first), depth first: the top frame, then its callers.
    private static func frames(_ tree: [String: Any]) -> [(name: String?, uuid: UUID?, offset: UInt64?)] {
        let stacks = tree["callStacks"] as? [[String: Any]] ?? []
        let stack = stacks.first { $0["threadAttributed"] as? Bool == true } ?? stacks.first
        var out: [(name: String?, uuid: UUID?, offset: UInt64?)] = []
        func walk(_ f: [String: Any]) {
            out.append((f["binaryName"] as? String, (f["binaryUUID"] as? String).flatMap(UUID.init(uuidString:)),
                        (f["offsetIntoBinaryTextSegment"] as? NSNumber)?.uint64Value))
            for sub in f["subFrames"] as? [[String: Any]] ?? [] { walk(sub) }
        }
        for f in stack?["callStackRootFrames"] as? [[String: Any]] ?? [] { walk(f) }
        return out
    }

    /// "2.5 sec", "900 ms" -> milliseconds.
    static func milliseconds(_ s: String) -> Int? {
        let parts = s.split(separator: " ")
        guard let n = parts.first.flatMap({ Double($0) }) else { return nil }
        let unit = parts.dropFirst().first.map(String.init) ?? "sec"
        return Int((unit.hasPrefix("ms") ? n : n * 1_000).rounded())
    }

    // MARK: The event

    static func event(for raw: RawDiagnostic, ourImages: Set<String>)
        -> (TelemetryEvent, [TelemetryAttribute: TelemetryValue]) {
        let ourFrames = raw.frames.compactMap { f -> FrameRef? in
            guard let name = f.name, ourImages.contains(name), let uuid = f.uuid, let offset = f.offset else { return nil }
            return FrameRef(image: uuid, offset: offset)
        }
        var a: [TelemetryAttribute: TelemetryValue] = [:]
        if let v = raw.appVersion.flatMap(AppVersion.init) { a[.crashAppVersion] = .version(v) }
        a[.stackTopFrames] = .frames(Array(ourFrames.prefix(topFrames)))
        if let hash = stackHash(ourFrames) { a[.stackHash] = .token(hash) }
        switch raw.kind {
        case .crash:
            if let v = raw.exceptionType { a[.crashExceptionType] = .int(v) }
            if let v = raw.exceptionCode { a[.crashExceptionCode] = .int(v) }
            if let v = raw.signal { a[.crashSignal] = .int(v) }
            return (.crash, a)
        case .hang:
            if let v = raw.hangMs { a[.hangMs] = .int(v) }
            return (.hang, a)
        }
    }

    /// SHA-256 of our frames, one "<uuid>+0x<offset>" line each; the first 16 hex characters.
    static func stackHash(_ frames: [FrameRef]) -> StackHash? {
        let text = frames.map { "\($0.image.uuidString)+0x\(String($0.offset, radix: 16))\n" }.joined()
        let hex = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        return StackHash(rawValue: String(hex.prefix(16)))
    }

    // MARK: Daily metrics

    /// `mtr.daily_metrics`: the launch time (the count-weighted middle of the buckets, in ms),
    /// the number of hangs, and the app version. No other metric goes out.
    static func event(for d: DailyMetrics) -> (TelemetryEvent, [TelemetryAttribute: TelemetryValue]) {
        var a: [TelemetryAttribute: TelemetryValue] = [.dailyHangCount: .int(d.hangs.reduce(0) { $0 + $1.count })]
        let launches = d.launch.reduce(0) { $0 + $1.count }
        if launches > 0 {
            let total = d.launch.reduce(0.0) { $0 + ($1.lowerMs + $1.upperMs) / 2 * Double($1.count) }
            a[.dailyLaunchMs] = .int(Int(total / Double(launches)))
        }
        if let v = d.appVersion.flatMap(AppVersion.init) { a[.dailyAppVersion] = .version(v) }
        return (.dailyMetrics, a)
    }

    /// Records one day's metrics.
    public static func handle(_ daily: DailyMetrics) {
        let (event, attributes) = event(for: daily)
        Telemetry.record(event, attributes: attributes)
    }

    /// The daily metrics of an `MXMetricPayload` (before macOS 27).
    static func daily(_ p: MXMetricPayload) -> DailyMetrics {
        DailyMetrics(launch: buckets(p.applicationLaunchMetrics?.histogrammedOptimizedTimeToFirstDraw),
                     hangs: buckets(p.applicationResponsivenessMetrics?.histogrammedApplicationHangTime),
                     appVersion: p.latestApplicationVersion)
    }

    private static func buckets(_ h: MXHistogram<UnitDuration>?) -> [DailyMetrics.Bucket] {
        guard let h else { return [] }
        return h.bucketEnumerator.compactMap { $0 as? MXHistogramBucket<UnitDuration> }.map {
            DailyMetrics.Bucket(lowerMs: $0.bucketStart.converted(to: .milliseconds).value,
                                upperMs: $0.bucketEnd.converted(to: .milliseconds).value, count: $0.bucketCount)
        }
    }

    /// The same for a macOS 27 `MetricReport` (its full-day entry).
    @available(macOS 27.0, *)
    static func daily(_ r: MetricReport) -> DailyMetrics {
        func buckets(_ h: Histogram<UnitDuration>) -> [DailyMetrics.Bucket] {
            h.buckets.map { DailyMetrics.Bucket(lowerMs: $0.lowerBound.converted(to: .milliseconds).value,
                                                upperMs: $0.upperBound.converted(to: .milliseconds).value,
                                                count: $0.count) }
        }
        var launch: [DailyMetrics.Bucket] = [], hangs: [DailyMetrics.Bucket] = []
        let values = r.intervalEntries.isEmpty ? [] : r.intervalEntries.fullDayEntry.values
        for value in values {
            switch value {
            case .optimizedTimeToFirstDraw(let m): launch += buckets(m.histogram)
            case .hangTime(let m): hangs += buckets(m.histogram)
            default: break
            }
        }
        return DailyMetrics(launch: launch, hangs: hangs, appVersion: r.environment?.latestApplicationVersion)
    }

    // MARK: Handling

    /// Keeps the payload locally, then records its crashes and hangs.
    public static func handle(payloadJSON: Data, folder: URL = folder, ourImages: Set<String> = ourImages) {
        guard keep(payloadJSON, in: folder) else { return }
        record(diagnostics(fromPayloadJSON: payloadJSON), ourImages: ourImages)
    }

    /// The same for a macOS 27 `DiagnosticReport`: a crash or hang is kept as its JSON, then recorded.
    @available(macOS 27.0, *)
    static func handle(report: DiagnosticReport, folder: URL = folder, ourImages: Set<String> = ourImages) {
        guard let raw = raw(report) else { return } // CPU use, disk writes or a launch
        if let data = try? JSONEncoder().encode(report), !keep(data, in: folder) { return }
        record([raw], ourImages: ourImages)
    }

    @available(macOS 27.0, *)
    static func raw(_ report: DiagnosticReport) -> RawDiagnostic? {
        func frames(_ tree: CallStackTree) -> [(name: String?, uuid: UUID?, offset: UInt64?)] {
            let thread = tree.callStackThreads.first { $0.threadAttributed == true } ?? tree.callStackThreads.first
            var out: [(name: String?, uuid: UUID?, offset: UInt64?)] = []
            func walk(_ f: CallStackFrame) {
                out.append((f.binaryName(from: tree), f.binaryUUID, f.offsetIntoBinaryTextSegment))
                for sub in f.subFrames { walk(sub) }
            }
            for f in thread?.rootFrames ?? [] { walk(f) }
            return out
        }
        let version = report.environment.applicationVersion
        switch report.result {
        case .crash(let c):
            return RawDiagnostic(kind: .crash, exceptionType: c.exceptionType,
                                 exceptionCode: c.exceptionCode.map { Int(truncatingIfNeeded: $0) }, signal: c.signal,
                                 hangMs: nil, appVersion: version, frames: frames(c.callStackTree))
        case .hang(let h):
            return RawDiagnostic(kind: .hang, exceptionType: nil, exceptionCode: nil, signal: nil,
                                 hangMs: Int(h.hangDuration.converted(to: .milliseconds).value.rounded()),
                                 appVersion: version, frames: frames(h.callStackTree))
        default:
            return nil
        }
    }

    private static func record(_ raws: [RawDiagnostic], ourImages: Set<String>) {
        for raw in raws {
            let (event, attributes) = event(for: raw, ourImages: ourImages)
            Telemetry.record(event, attributes: attributes)
            var ourFrames = 0
            if case .frames(let f)? = attributes[.stackTopFrames] { ourFrames = f.count }
            Diag.log(.telemetry, .notice, event == .crash ? "metrickit crash report" : "metrickit hang report",
                     fields: ["frames": .int(ourFrames)])
        }
    }

    /// The diagnostics in the JSON of a kept file, in one of the two forms, and when they were: only the
    /// form of macOS 27 says it (#509).
    private static func read(_ data: Data) -> (raws: [RawDiagnostic], date: Date?) {
        if #available(macOS 27.0, *), let report = try? JSONDecoder().decode(DiagnosticReport.self, from: data) {
            return (raw(report).map { [$0] } ?? [], report.timeRange.end)
        }
        return (diagnostics(fromPayloadJSON: data), nil)
    }

    /// One line per kept payload, newest first, for Copy Diagnostics (#328): when it was (else when it
    /// came), and per crash or hang only numbers (exception type and code, signal, hang time), the
    /// app version and how many frames are ours. No binary names, paths or messages.
    public static func summaries(folder: URL = folder, ourImages: Set<String> = ourImages, limit: Int = 10) -> [String] {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .prefix(limit)
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.timeZone = TimeZone(identifier: "UTC")
        time.dateFormat = "yyyy-MM-dd HH:mm 'UTC'"
        return files.map { url in
            let ms = Double(url.lastPathComponent.split(separator: "-").first ?? "") ?? 0
            let came = Date(timeIntervalSince1970: ms / 1_000)
            let (raws, date) = (try? Data(contentsOf: url)).map(read) ?? ([], nil)
            // A time that cannot be right (0, or after the report came) is not shown.
            let was = date.flatMap { $0 <= came && $0 > came.addingTimeInterval(-366 * 86_400) ? $0 : nil }
            let when = ms > 0 ? time.string(from: was ?? came) : "?"
            guard !raws.isEmpty else { return "\(when): a report with no crash or hang this app reads" }
            return "\(when): " + raws.map { r in
                let ours = r.frames.filter { $0.name.map(ourImages.contains) == true }.count
                var parts: [String] = []
                switch r.kind {
                case .crash:
                    parts.append("crash")
                    if let v = r.exceptionType { parts.append("exception type \(v)") }
                    if let v = r.exceptionCode { parts.append("code \(v)") }
                    if let v = r.signal { parts.append("signal \(v)") }
                case .hang:
                    parts.append("hang")
                    if let v = r.hangMs { parts.append("\(v) ms") }
                }
                if let v = r.appVersion.flatMap(AppVersion.init) { parts.append("app \(v)") }
                parts.append("\(ours) frames of ours")
                return parts.joined(separator: ", ")
            }.joined(separator: "; ")
        }
    }

    /// Writes `data` into `folder` and removes the oldest files past `keepLimit`. False when the same
    /// report is there: Apple's documentation does not say that MetricKit gives each one only one time.
    static func keep(_ data: Data, in folder: URL) -> Bool {
        let fm = FileManager.default
        func object(_ data: Data) -> NSDictionary? { (try? JSONSerialization.jsonObject(with: data)) as? NSDictionary }
        let new = object(data)
        let old = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        if new != nil, old.contains(where: { (try? Data(contentsOf: $0)).flatMap(object) == new }) { return false }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "\(Int(Date().timeIntervalSince1970 * 1_000))-\(UUID().uuidString.prefix(8)).json"
        try? data.write(to: folder.appending(path: name), options: .atomic)
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for old in files.dropLast(keepLimit) { try? fm.removeItem(at: old) }
        return true
    }

    /// True once when `MTRDebugCrash` is set in a dev build (a release build ignores it); the
    /// key is cleared first, so the relaunch does not crash again.
    public static func takeDebugCrash(channel: BuildInfo.Channel, defaults: UserDefaults) -> Bool {
        guard channel == .dev, defaults.bool(forKey: debugCrashKey) else { return false }
        defaults.removeObject(forKey: debugCrashKey)
        return true
    }
}

/// One day's MetricKit metrics, as histograms in ms (#323).
public struct DailyMetrics: Sendable, Equatable {
    public struct Bucket: Sendable, Equatable {
        public let lowerMs: Double, upperMs: Double, count: Int
        public init(lowerMs: Double, upperMs: Double, count: Int) { (self.lowerMs, self.upperMs, self.count) = (lowerMs, upperMs, count) }
    }
    public let launch: [Bucket]
    public let hangs: [Bucket]
    public let appVersion: String?
    public init(launch: [Bucket], hangs: [Bucket], appVersion: String?) {
        (self.launch, self.hangs, self.appVersion) = (launch, hangs, appVersion)
    }
}

/// Receives MetricKit diagnostics and the daily metrics (#323): `MetricManager` on macOS 27+,
/// `MXMetricManager` before. Past diagnostics are read at start; new payloads come as
/// MetricKit delivers them.
public final class CrashReporter: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    public static let shared = CrashReporter()
    private var manager: AnyObject?
    private var task: Task<Void, Never>?

    public func start() {
        guard manager == nil else { return }
        if #available(macOS 27.0, *) {
            let m = MetricManager()
            manager = m
            task = Task.detached(priority: .utility) {
                await withTaskGroup(of: Void.self) { g in
                    g.addTask { for await report in m.diagnosticReports { CrashReports.handle(report: report) } }
                    g.addTask { for await report in m.metricReports { CrashReports.handle(CrashReports.daily(report)) } }
                }
            }
        } else {
            let m = MXMetricManager.shared
            manager = m
            m.add(self)
            let past = m.pastDiagnosticPayloads
            DispatchQueue.global(qos: .utility).async {
                for p in past { CrashReports.handle(payloadJSON: p.jsonRepresentation()) }
            }
        }
    }

    public func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for p in payloads { CrashReports.handle(payloadJSON: p.jsonRepresentation()) }
    }

    public func didReceive(_ payloads: [MXMetricPayload]) {
        for p in payloads { CrashReports.handle(CrashReports.daily(p)) }
    }
}
