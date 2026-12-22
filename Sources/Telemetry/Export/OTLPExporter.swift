// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import Foundation

/// Sends spans and events to the OTLP/HTTP endpoint (#315). An actor: no work on the main
/// thread, never in the way of the Pages flow.
///
/// - Memory: at most 500 items; when full the oldest go, counted as `mtr.telemetry.dropped`.
/// - Disk: the queue is kept as JSONL in `folder` after each change (1 MB at most; a file
///   older than 7 days is deleted), so queued items survive a quit or a crash.
/// - Retry: a transport error, 429 or 5xx waits 60 s, then twice as long each time up to
///   6 h, with jitter; `Retry-After` wins. Another 4xx drops the batch.
/// - 401 or 403: the key was revoked. Sending stops and the queue is cleared until the app
///   version changes (deleting the key is the remote off switch).
actor OTLPExporter {
    static let memoryLimit = 500
    static let diskLimit = 1_000_000
    static let maxAge: TimeInterval = 7 * 86_400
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
    private let jitter: @Sendable () -> Double

    private(set) var buffer: [ExportItem] = []
    /// The last 100 request bodies, byte for byte (Privacy > Show Data Sent, #316).
    private(set) var recentBodies: [Data] = []
    static let recentLimit = 100
    /// Consent was withdrawn: nothing more is kept or sent by this exporter.
    private(set) var closed = false
    private(set) var dropped = 0
    private(set) var stopped = false
    private(set) var nextAttempt: Date?
    private var failures = 0
    private var sending = false
    /// Items of the buffer's front in the batch being sent (fewer if the cap drops some).
    private var inFlight = 0
    /// Sees whether exporter work ran on the main thread (tests).
    var onWork: (@Sendable (_ onMain: Bool) -> Void)?

    var queueURL: URL { folder.appending(path: "queue.jsonl") }

    init(config: TelemetryConfig, resource: [(key: String, value: String)], version: String, folder: URL,
         session: URLSession = OTLPExporter.makeSession(), defaults: UserDefaults = .standard,
         now: @escaping @Sendable () -> Date = { Date() },
         jitter: @escaping @Sendable () -> Double = { Double.random(in: 0.8...1.2) }) {
        self.config = config
        self.resource = OTLP.resource(resource)
        scope = OTLP.Scope(name: "mtr", version: version)
        self.version = version
        self.folder = folder
        self.session = session
        self.defaults = defaults
        self.now = now
        self.jitter = jitter
        // Stopped by a 401/403 for this version: stays stopped; a new version tries again.
        if let v = defaults.string(forKey: Self.stoppedVersionKey) {
            if v == version { stopped = true } else { defaults.removeObject(forKey: Self.stoppedVersionKey) }
        }
    }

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

    /// Reads the queue a run before left (not older than 7 days).
    func load() {
        work()
        guard !stopped else { return clearDisk() }
        let fm = FileManager.default
        if let attrs = try? fm.attributesOfItem(atPath: queueURL.path), let date = attrs[.modificationDate] as? Date,
           now().timeIntervalSince(date) > Self.maxAge {
            clearDisk()
            return
        }
        guard let text = try? String(contentsOf: queueURL, encoding: .utf8) else { return }
        let items = text.split(separator: "\n").compactMap { try? JSONDecoder().decode(ExportItem.self, from: Data($0.utf8)) }
        buffer = Array((items + buffer).suffix(Self.memoryLimit))
    }

    func add(_ items: [ExportItem]) async {
        work()
        guard !stopped, !closed, !items.isEmpty else { return }
        buffer += items
        if buffer.count > Self.memoryLimit {
            let over = buffer.count - Self.memoryLimit
            dropped += over
            buffer.removeFirst(over)
            inFlight = max(0, inFlight - over)
        }
        persist()
        if buffer.count >= Self.flushAt { await flush() }
    }

    private func persist() {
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

    /// Sends what is queued, unless stopped or waiting for a retry.
    @discardableResult
    func flush() async -> Result {
        work()
        guard !stopped else { return .stopped }
        guard !closed else { return .skipped }
        if let next = nextAttempt, now() < next { return .skipped }
        guard !sending, !buffer.isEmpty || dropped > 0 else { return .skipped }
        sending = true
        defer { sending = false }
        var batch = buffer
        inFlight = batch.count
        let droppedSent = dropped
        if droppedSent > 0 {
            batch.append(ExportItem(event: TelemetryRecord(event: .telemetryDropped,
                                                           attributes: [.count: .int(droppedSent)], time: now())))
        }
        let result = await send(batch)
        work()
        guard !closed else { return .skipped } // `close` cleared the queue: write nothing back
        switch result {
        case .sent, .dropped:
            buffer.removeFirst(min(buffer.count, inFlight))
            dropped -= droppedSent
            failures = 0
            nextAttempt = nil
            persist()
        case .retryLater(let after):
            failures += 1
            let backoff = min(Self.maxDelay, Self.firstDelay * pow(2, Double(failures - 1))) * jitter()
            nextAttempt = now().addingTimeInterval(after ?? backoff)
        case .stop:
            stopped = true
            buffer = []
            dropped = 0
            clearDisk()
            defaults.set(version, forKey: Self.stoppedVersionKey)
        }
        switch result {
        case .sent: return .sent
        case .dropped: return .dropped
        case .retryLater: return .retryLater
        case .stop: return .stopped
        }
    }

    private enum SendResult { case sent, dropped, retryLater(TimeInterval?), stop }

    private func send(_ batch: [ExportItem]) async -> SendResult {
        var worst = SendResult.sent
        let parts: [(String, (([ExportItem], OTLP.Resource, OTLP.Scope) throws -> Data))] = [
            ("v1/traces", OTLP.traces), ("v1/logs", OTLP.logs),
        ]
        for (path, encode) in parts {
            // Turned off while the request before was on its way: no more requests.
            guard !closed else { return .dropped }
            let kind: ExportItem.Kind = path == "v1/traces" ? .span : .log
            guard batch.contains(where: { $0.kind == kind }), let body = try? encode(batch, resource, scope) else { continue }
            var request = URLRequest(url: config.endpoint.appending(path: path))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            for (k, v) in config.headers { request.setValue(v, forHTTPHeaderField: k) }
            request.httpBody = body
            recentBodies.append(body)
            if recentBodies.count > Self.recentLimit { recentBodies.removeFirst(recentBodies.count - Self.recentLimit) }
            let r: SendResult
            do {
                let (_, response) = try await session.data(for: request)
                r = Self.classify(response as? HTTPURLResponse)
            } catch {
                r = .retryLater(nil) // offline, asleep, a timeout
            }
            Diag.log(.telemetry, .info, "telemetry send", fields: ["items": .int(batch.filter { $0.kind == kind }.count)])
            switch r {
            case .stop: return .stop
            case .retryLater: worst = r
            case .dropped: if case .sent = worst { worst = .dropped }
            case .sent: break
            }
        }
        return worst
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

    /// Consent withdrawn (#316): the queue goes at once, from memory and from disk, and
    /// nothing more is kept or sent.
    func close() {
        work()
        closed = true
        buffer = []
        dropped = 0
        inFlight = 0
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
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                await exporter.flush()
            }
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

    /// Replaced by a new exporter on the same queue (a new install ID): no more timer sends.
    func retire() { timer?.cancel() }

    /// Consent withdrawn: no more timer sends, the queue cleared.
    func close() async {
        timer?.cancel()
        await exporter.close()
    }
}
