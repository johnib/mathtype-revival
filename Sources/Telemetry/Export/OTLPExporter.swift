// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import Foundation

/// Sends spans and events to the OTLP/HTTP endpoint (#315). An actor: no work on the main
/// thread, never in the way of the Pages flow.
///
/// - Memory: at most 500 items; when full the oldest go, counted as `mtr.telemetry.dropped`.
/// - Disk: the queue is kept as JSONL in `folder` after each change (1 MB at most), so queued items
///   survive a quit or a crash. Its file name has the install ID: a queue never goes out with another
///   ID (#508).
/// - Age: an item is deleted after 7 days, from memory and disk (PRIVACY.md). One with a time in the future, as the
///   clock went back, is as old as now (#552).
/// - One time (#508): items leave the queue, on disk too, before their request, and come back only when
///   the request failed. After a quit during a request the next run does not send them again.
/// - Retry: a transport error, 429 or 5xx waits 60 s, then twice as long each time up to
///   6 h, with jitter; `Retry-After` wins. Another 4xx drops the batch. A new time of the clock does not change
///   a wait (#552).
/// - 401 or 403: the key was revoked. Sending stops and the queue is cleared until the app
///   version changes (deleting the key is the remote off switch).
actor OTLPExporter {
    static let memoryLimit = 500
    static let diskLimit = 1_000_000
    static let maxAge: TimeInterval = 7 * 86_400
    /// So far ahead a time is right: macOS corrects the clock in small steps all the time.
    static let clockStep: TimeInterval = 60
    static let firstDelay: TimeInterval = 60
    static let maxDelay: TimeInterval = 6 * 3_600
    static let flushAt = 100
    /// Headers that never go into a log line, the diagnostics file or Copy Diagnostics.
    static let sensitiveHeaders: Set<String> = ["x-honeycomb-team"]
    static let stoppedVersionKey = "MTRTelemetryStoppedVersion"

    private let config: TelemetryConfig
    private let resource: OTLP.Resource
    private let scope: OTLP.Scope
    private let version: String
    private let folder: URL
    private let session: URLSession
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private let uptime: @Sendable () -> TimeInterval
    private let jitter: @Sendable () -> Double

    private(set) var buffer: [ExportItem] = []
    /// The last 100 request bodies, byte for byte (Privacy > Show Data Sent, #316).
    private(set) var recentBodies: [Data] = []
    static let recentLimit = 100
    /// Consent was withdrawn: nothing more is kept or sent by this exporter.
    private(set) var closed = false
    private(set) var dropped = 0
    private(set) var stopped = false
    /// In the time of `uptime`.
    private(set) var nextAttempt: TimeInterval?
    private var failures = 0
    private var sending = false
    private var loaded = false
    /// Sees whether exporter work ran on the main thread (tests).
    var onWork: (@Sendable (_ onMain: Bool) -> Void)?

    nonisolated let queueURL: URL

    init(config: TelemetryConfig, resource: [(key: String, value: String)], version: String, folder: URL,
         session: URLSession = OTLPExporter.makeSession(), defaults: UserDefaults = .standard,
         now: @escaping @Sendable () -> Date = { Date() },
         uptime: @escaping @Sendable () -> TimeInterval = { OTLPExporter.uptime() },
         jitter: @escaping @Sendable () -> Double = { Double.random(in: 0.8...1.2) }) {
        self.config = config
        self.resource = OTLP.resource(resource)
        scope = OTLP.Scope(name: "mtr", version: version)
        self.version = version
        self.folder = folder
        queueURL = folder.appending(path: "queue-\(resource.first { $0.key == "mtr.install.id" }?.value ?? "none").jsonl")
        self.session = session
        self.defaults = defaults
        self.now = now
        self.uptime = uptime
        self.jitter = jitter
        // Stopped by a 401/403 for this version: stays stopped; a new version tries again.
        if let v = defaults.string(forKey: Self.stoppedVersionKey) {
            if v == version { stopped = true } else { defaults.removeObject(forKey: Self.stoppedVersionKey) }
        }
    }

    /// Seconds since a fixed time, with the sleep of the Mac. Nobody can set this clock.
    static func uptime() -> TimeInterval { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }

    /// No cookies, no cache, nothing kept between launches.
    static func makeSession(protocols: [AnyClass]? = nil) -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 30
        if let protocols { c.protocolClasses = protocols }
        return URLSession(configuration: c)
    }

    /// The headers as they may be logged: sensitive values replaced.
    static func redacted(_ headers: [String: String]) -> [String: String] {
        headers.reduce(into: [:]) { $0[$1.key] = sensitiveHeaders.contains($1.key.lowercased()) ? "<redacted>" : $1.value }
    }

    // MARK: Queue

    /// Reads the queue a run before left, one time, before anything else happens to the queue. Queues
    /// of another install ID are deleted.
    func load() {
        work()
        guard !loaded, !closed else { return }
        loaded = true
        Self.deleteQueues(in: folder, except: queueURL)
        guard !stopped else { return clearDisk() }
        guard let text = try? String(contentsOf: queueURL, encoding: .utf8) else { return }
        buffer = text.split(separator: "\n").compactMap { try? JSONDecoder().decode(ExportItem.self, from: Data($0.utf8)) }
        trim()
        deleteOld()
    }

    /// Deletes the queue files in `folder`.
    static func deleteQueues(in folder: URL, except keep: URL? = nil) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        where name.hasPrefix("queue") && name != keep?.lastPathComponent {
            try? fm.removeItem(at: folder.appending(path: name))
        }
    }

    func add(_ items: [ExportItem]) async {
        load()
        guard !stopped, !closed, !items.isEmpty else { return }
        buffer += items
        trim()
        persist()
        if buffer.count >= Self.flushAt { await flush() }
    }

    /// Keeps the newest `memoryLimit` items and counts the others.
    private func trim() {
        let over = buffer.count - Self.memoryLimit
        guard over > 0 else { return }
        dropped += over
        buffer.removeFirst(over)
    }

    /// Deletes the items that are older than 7 days (or that far in the future: the clock was wrong). Others in the
    /// future go back together, the newest one to now: their 7 days begin here at the latest.
    private func deleteOld() {
        let now = now(), t = now.timeIntervalSince1970, date = ExportItem.nanos(now)
        let count = buffer.count
        buffer.removeAll { abs(t - Double($0.end) / 1e9) > Self.maxAge }
        let limit = date + UInt64(Self.clockStep * 1e9)
        let newest = buffer.map(\.end).max() ?? 0
        for i in buffer.indices where buffer[i].end > limit {
            buffer[i].start -= min(buffer[i].start, newest - date)
            buffer[i].end -= newest - date
        }
        if buffer.count != count || newest > limit { persist() }
    }

    private func persist() {
        guard !buffer.isEmpty else { return clearDisk() }
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var lines: [Data] = []
        var size = 0
        // The newest first, within the size cap.
        for item in buffer.reversed() {
            guard let d = try? JSONEncoder().encode(item), size + d.count + 1 <= Self.diskLimit else { break }
            lines.append(d)
            size += d.count + 1
        }
        var data = Data()
        for l in lines.reversed() { data.append(l); data.append(0x0A) }
        try? data.write(to: queueURL, options: .atomic)
    }

    private func clearDisk() { try? FileManager.default.removeItem(at: queueURL) }

    // MARK: Send

    enum Result: Equatable { case sent, retryLater, dropped, stopped, skipped }

    /// Sends what is queued, unless stopped or waiting for a retry: one request for the spans, one for
    /// the events. Each has its own answer (#508).
    @discardableResult
    func flush() async -> Result {
        load()
        guard !stopped else { return .stopped }
        guard !closed else { return .skipped }
        deleteOld() // also while nothing can be sent
        if let next = nextAttempt, uptime() < next { return .skipped }
        guard !sending, !buffer.isEmpty || dropped > 0 else { return .skipped }
        sending = true
        defer { sending = false }
        var result = Result.sent
        var wait: TimeInterval?
        for kind in [ExportItem.Kind.span, .log] {
            let items = buffer.filter { $0.kind == kind }
            let droppedSent = kind == .log ? dropped : 0
            guard !items.isEmpty || droppedSent > 0 else { continue }
            var batch = items
            if droppedSent > 0 {
                batch.append(ExportItem(event: TelemetryRecord(event: .telemetryDropped,
                                                               attributes: [.count: .int(droppedSent)], time: now())))
            }
            buffer.removeAll { $0.kind == kind }
            dropped -= droppedSent
            persist()
            let answer = await send(batch, kind)
            work()
            guard !closed else { return .skipped } // `close` cleared the queue: nothing comes back
            switch answer {
            case .sent: break
            case .dropped: if result == .sent { result = .dropped }
            case .retryLater(let after):
                result = .retryLater
                wait = [wait, after].compactMap { $0 }.max()
                buffer = items + buffer
                dropped += droppedSent
                trim()
                persist()
            case .stop:
                stopped = true
                buffer = []
                dropped = 0
                clearDisk()
                defaults.set(version, forKey: Self.stoppedVersionKey)
                return .stopped
            }
        }
        if result == .retryLater {
            failures += 1
            let backoff = min(Self.maxDelay, Self.firstDelay * pow(2, Double(failures - 1))) * jitter()
            nextAttempt = uptime() + (wait ?? backoff)
        } else {
            failures = 0
            nextAttempt = nil
        }
        return result
    }

    private enum SendResult { case sent, dropped, retryLater(TimeInterval?), stop }

    /// One request with `batch`, which has items of `kind` only.
    private func send(_ batch: [ExportItem], _ kind: ExportItem.Kind) async -> SendResult {
        let body: Data
        do {
            body = try kind == .span ? OTLP.traces(batch, resource: resource, scope: scope)
                : OTLP.logs(batch, resource: resource, scope: scope)
        } catch { return .dropped }
        var request = URLRequest(url: config.endpoint.appending(path: kind == .span ? "v1/traces" : "v1/logs"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in config.headers { request.setValue(v, forHTTPHeaderField: k) }
        request.httpBody = body
        recentBodies.append(body)
        if recentBodies.count > Self.recentLimit { recentBodies.removeFirst(recentBodies.count - Self.recentLimit) }
        let result: SendResult
        do {
            let (_, response) = try await session.data(for: request)
            result = Self.classify(response as? HTTPURLResponse)
        } catch {
            result = .retryLater(nil) // offline, asleep, a timeout
        }
        Diag.log(.telemetry, .info, "telemetry send", fields: ["items": .int(batch.count)])
        return result
    }

    private static func classify(_ r: HTTPURLResponse?) -> SendResult {
        guard let r else { return .retryLater(nil) }
        switch r.statusCode {
        case 200..<300: return .sent
        case 401, 403: return .stop
        case 429, 500..<600:
            let after = r.value(forHTTPHeaderField: "Retry-After").flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
            return .retryLater(after)
        default: return .dropped
        }
    }

    /// Consent withdrawn (#316), or a new install ID (#508): the queue goes at once, from memory and
    /// from disk, and nothing more is kept or sent.
    func close() {
        work()
        closed = true
        buffer = []
        dropped = 0
        nextAttempt = nil
        clearDisk()
    }

    /// What waits to be sent, as the request bodies it would make (none when the queue is empty).
    func queuedBodies() -> [Data] {
        work()
        guard !buffer.isEmpty else { return [] }
        var out: [Data] = []
        if buffer.contains(where: { $0.kind == .span }), let d = try? OTLP.traces(buffer, resource: resource, scope: scope) { out.append(d) }
        if buffer.contains(where: { $0.kind == .log }), let d = try? OTLP.logs(buffer, resource: resource, scope: scope) { out.append(d) }
        return out
    }

    private func work() { onWork?(Thread.isMainThread) }
    func setOnWork(_ f: @escaping @Sendable (Bool) -> Void) { onWork = f }
}

/// The sink the app installs when the gate is open (#315): hands spans and events to the
/// exporter, and flushes every 300 s.
final class ExporterSink: TelemetrySink, @unchecked Sendable {
    let exporter: OTLPExporter
    private var timer: Task<Void, Never>?

    init(exporter: OTLPExporter, every interval: TimeInterval = 300) {
        self.exporter = exporter
        Task { await exporter.load() }
        timer = Task { [exporter] in
            // The sleep throws when the task is cancelled: no send after `stopTimer` (#508).
            while (try? await Task.sleep(for: .seconds(interval))) != nil { await exporter.flush() }
        }
    }

    deinit { timer?.cancel() }

    var isEnabled: Bool { true }

    func deliver(_ records: [TelemetryRecord]) {
        let items = records.map(ExportItem.init(event:))
        Task { await exporter.add(items) }
    }

    func record(_ span: SpanRecord) {
        let item = ExportItem(span: span)
        Task { await exporter.add([item]) }
    }

    /// Best effort, for the quit: waits at most `seconds`.
    func flush(within seconds: TimeInterval) {
        let done = DispatchSemaphore(value: 0)
        Task.detached { [exporter] in
            await exporter.flush()
            done.signal()
        }
        _ = done.wait(timeout: .now() + seconds)
    }

    func flushSoon() { Task { await exporter.flush() } }

    /// Ends the timer, with no last send.
    func stopTimer() async {
        timer?.cancel()
        await timer?.value
    }

    /// Consent withdrawn, or a new install ID: no more timer sends, the queue cleared.
    func close() async {
        timer?.cancel()
        await exporter.close()
    }
}
