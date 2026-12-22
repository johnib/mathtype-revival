// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import Foundation
import Testing
@testable import Telemetry

// The exporter's tests (#315). No request leaves the process: the session's only protocol is
// `Stub`, and the endpoint is http://127.0.0.1:9 (discard), so even a stub that did not
// answer could reach only this Mac. Each test has its own path prefix in that endpoint.

/// Answers the exporter's requests in process. One handler per test, by the URL's first
/// path component.
final class Stub: URLProtocol, @unchecked Sendable {
    struct Seen: Sendable { let url: URL; let headers: [String: String]; let body: Data; let onMain: Bool }
    final class Test: @unchecked Sendable {
        let lock = NSLock()
        var statuses: [(Int, [String: String])] = []
        var seen: [Seen] = []
        /// Runs for each request before its answer (off the main thread; it may wait).
        var onRequest: (@Sendable (URL) -> Void)?
        /// The answer for the next request: the first status queued, else the last one.
        func next() -> (Int, [String: String]) {
            lock.withLock { statuses.count > 1 ? statuses.removeFirst() : (statuses.first ?? (200, [:])) }
        }
        func answer(_ codes: Int..., headers: [String: String] = [:]) { lock.withLock { statuses = codes.map { ($0, headers) } } }
        var requests: [Seen] { lock.withLock { seen } }
    }
    nonisolated(unsafe) static var tests: [String: Test] = [:]
    static let lock = NSLock()

    static func register() -> (String, Test) {
        let id = UUID().uuidString
        let t = Test()
        lock.withLock { tests[id] = t }
        return (id, t)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let id = url.pathComponents.dropFirst().first ?? ""
        guard let t = Self.lock.withLock({ Self.tests[id] }), url.host == "127.0.0.1" else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        var body = request.httpBody ?? Data()
        if body.isEmpty, let s = request.httpBodyStream {
            s.open()
            var buf = [UInt8](repeating: 0, count: 65_536)
            while s.hasBytesAvailable { let n = s.read(&buf, maxLength: buf.count); if n <= 0 { break }; body.append(buf, count: n) }
            s.close()
        }
        t.lock.withLock { t.seen.append(Seen(url: url, headers: request.allHTTPHeaderFields ?? [:], body: body, onMain: Thread.isMainThread)) }
        t.lock.withLock { t.onRequest }?(url)
        let (status, headers) = t.next()
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// A clock the test moves.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    // Now: the queue file's age is read from its real modification time.
    private var t = Date()
    private var up: TimeInterval = 1_000
    var now: Date { lock.withLock { t } }
    var uptime: TimeInterval { lock.withLock { up } }
    /// Time goes on, and that is never back.
    func advance(_ s: TimeInterval) { lock.withLock { t += s; up += max(0, s) } }
    /// Someone sets the clock of the Mac.
    func set(_ s: TimeInterval) { lock.withLock { t += s } }
}

private struct Rig {
    let id: String
    let stub: Stub.Test
    let clock = TestClock()
    let folder: URL
    let defaults: UserDefaults
    let defaultsDir: URL
    var config: TelemetryConfig {
        TelemetryConfig(info: ["MTRHoneycombIngestKey": "secret-key-123"],
                        env: ["OTEL_EXPORTER_OTLP_ENDPOINT": "http://127.0.0.1:9/\(id)",
                              "OTEL_EXPORTER_OTLP_HEADERS": "x-honeycomb-team=secret-key-123"])
    }

    init() {
        (id, stub) = Stub.register()
        folder = FileManager.default.temporaryDirectory.appending(path: "mtr-export-\(UUID().uuidString)")
        defaultsDir = FileManager.default.temporaryDirectory.appending(path: "MTRTests.\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: defaultsDir, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: defaultsDir.appending(path: "settings").path)!
    }

    func exporter(version: String = "1.0.0", installID: String = "A") -> OTLPExporter {
        let clock = clock
        nonisolated(unsafe) let d = defaults
        return OTLPExporter(config: config, resource: [("service.name", "mathtype-revival"), ("mtr.install.id", installID)],
                            version: version,
                            folder: folder, session: OTLPExporter.makeSession(protocols: [Stub.self]),
                            defaults: d, now: { clock.now }, uptime: { clock.uptime }, jitter: { 1.0 })
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults().removePersistentDomain(forName: defaultsDir.appending(path: "settings").path)
        try? FileManager.default.removeItem(at: defaultsDir)
    }
}

private func event(_ n: Int, _ e: TelemetryEvent = .exportCopied, at time: Date = Date()) -> ExportItem {
    ExportItem(event: TelemetryRecord(event: e, attributes: [.count: .int(n)], time: time))
}

/// The `mtr.count` of each waiting item, in order.
private func counts(_ x: OTLPExporter) async -> [ExportItem.Value?] { await x.buffer.map { $0.attributes["mtr.count"] } }

private func names(in body: Data) -> [String] {
    (try? JSONSerialization.jsonObject(with: body) as? [String: Any]).flatMap {
        (($0["resourceLogs"] as? [[String: Any]])?.first?["scopeLogs"] as? [[String: Any]])?.first?["logRecords"] as? [[String: Any]]
    }?.compactMap { $0["eventName"] as? String } ?? []
}

/// A queue file older than 7 days is not sent: it is deleted at the start.
@Test func aQueueOlderThanSevenDaysIsDeleted() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(503)
    let a = rig.exporter()
    await a.add([event(1)])
    rig.clock.advance(8 * 86_400)
    let b = rig.exporter()
    await b.load()
    #expect(await b.buffer.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: await b.queueURL.path))
}

/// #508: each event has its own 7 days. A newer event does not keep an older one, on disk or in
/// memory, and a run that is offline for days deletes them too.
@Test func eachEventIsDeletedAfterSevenDays() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(503)
    let a = rig.exporter()
    await a.add([event(1, at: rig.clock.now)])
    rig.clock.advance(6 * 86_400)
    // Day 6: the next run keeps it and adds one.
    let b = rig.exporter()
    await b.load()
    await b.add([event(2, at: rig.clock.now)])
    #expect(await counts(b) == [.int(1), .int(2)])
    #expect(await b.flush() == .retryLater)
    // Day 8, the same run, and the retry is not due yet: the send does nothing, the old event goes.
    rig.stub.answer(503, headers: ["Retry-After": "\(30 * 86_400)"])
    rig.clock.advance(61)
    #expect(await b.flush() == .retryLater)
    rig.clock.advance(2 * 86_400)
    #expect(await b.flush() == .skipped)
    #expect(await counts(b) == [.int(2)])
    let file = try String(contentsOf: await b.queueURL, encoding: .utf8)
    #expect(file.split(separator: "\n").count == 1, "the old event is still on disk")
    // Day 14, a new run: the second one is 8 days old.
    rig.clock.advance(6 * 86_400)
    let c = rig.exporter()
    await c.load()
    #expect(await c.buffer.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: await c.queueURL.path))
}

/// #508: the traces were taken and the logs were not: only the logs go out again.
@Test(arguments: [("logs", [200, 503, 200]), ("traces", [503, 200, 200])])
func onlyTheRequestThatFailedIsSentAgain(failed: String, codes: [Int]) async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.lock.withLock { rig.stub.statuses = codes.map { ($0, [:]) } }
    let x = rig.exporter()
    await x.add([ExportItem(span: try spanRecord()), event(1)])
    #expect(await x.flush() == .retryLater)
    #expect(await x.buffer.count == 1)
    rig.clock.advance(61)
    #expect(await x.flush() == .sent)
    #expect(rig.stub.requests.map(\.url.lastPathComponent) == ["traces", "logs", failed])
    #expect(await x.buffer.isEmpty)
}

/// #508: the app quits (or crashes) while a request waits for its answer. The server can have the
/// events already, so the next run does not send them again. What came after them is still there.
@Test func aQuitDuringASendDoesNotSendTheEventsAgain() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    let x = rig.exporter()
    let folder = rig.folder, seen = LockedLines()
    // The disk as a quit at this moment leaves it.
    rig.stub.onRequest = { _ in
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        seen.append(files.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined())
    }
    await x.add([event(1)])
    #expect(await x.flush() == .sent)
    #expect(seen.all == [""], "a quit here leaves the event on disk, and it goes out two times")
    // The answer was no: the event is on disk again.
    rig.stub.answer(503)
    await x.add([event(2)])
    #expect(await x.flush() == .retryLater)
    #expect(try String(contentsOf: await x.queueURL, encoding: .utf8).contains("mtr.export.copied"))
}

/// #508: events that come while a request is on its way wait for the next one, and two sends at
/// once give one request.
@Test func twoSendsAtOnceSendEachEventOneTime() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    let x = rig.exporter()
    rig.stub.onRequest = { _ in
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await x.add([event(2)])
            _ = await x.flush()
            done.signal()
        }
        done.wait()
    }
    await x.add([event(1)])
    _ = await x.flush()
    #expect(rig.stub.requests.count == 1)
    #expect(await counts(x) == [.int(2)])
    rig.stub.onRequest = nil
    _ = await x.flush()
    #expect(rig.stub.requests.count == 2)
    #expect(await x.buffer.isEmpty)
}

/// #508: the queue of a run before is read one time, also when an event comes first.
@Test func theQueueOfTheRunBeforeIsReadOneTime() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    await rig.exporter().add([event(1)])
    let b = rig.exporter()
    await b.add([event(2)])
    await b.load()
    await b.load()
    #expect(await counts(b) == [.int(1), .int(2)])
}

/// #508: the queue of one install ID never goes out with another one: an app that quit in the
/// middle of Reset ID, or an older version's queue, which does not say its ID.
@Test func aQueueOfAnotherInstallIDIsDeletedNotSent() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    await rig.exporter(installID: "A").add([event(1)])
    try Data("{}\n".utf8).write(to: rig.folder.appending(path: "queue.jsonl"))
    let b = rig.exporter(installID: "B")
    await b.load()
    #expect(await b.buffer.isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: rig.folder.path).isEmpty)
    #expect(await b.flush() == .skipped)
    #expect(rig.stub.requests.isEmpty)
}

/// #508: the end of a sink (Reset ID, Turn Off) ends its timer with no last send.
@Test func aStoppedTimerSendsNothing() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    let x = rig.exporter()
    let sink = ExporterSink(exporter: x)
    await x.add([event(1)])
    await sink.stopTimer()
    #expect(rig.stub.requests.isEmpty)
    #expect(await x.recentBodies.isEmpty, "a last request was made")
}

/// Queued events survive a restart: a new exporter on the same folder sends them.
@Test func queuedEventsSurviveARestart() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(503)
    do {
        let a = rig.exporter()
        await a.add([event(1, .appLaunch), event(2, .hotkeyRegisterFailed), event(3, .exportCopied)])
        #expect(await a.flush() == .retryLater)
    }
    rig.stub.answer(200)
    let b = rig.exporter()
    await b.load()
    #expect(await b.buffer.count == 3)
    #expect(await b.flush() == .sent)
    #expect(await b.buffer.isEmpty)
    let last = rig.stub.requests.last
    #expect(last?.url.path.hasSuffix("/v1/logs") == true)
    #expect(names(in: last?.body ?? Data()) == ["mtr.app.launch", "mtr.hotkey.register_failed", "mtr.export.copied"])
    // Sent: the queue on disk is empty, a third start has nothing to send.
    let c = rig.exporter()
    await c.load()
    #expect(await c.buffer.isEmpty)
}

/// At 500 the oldest go, and the next send says how many.
@Test func theCapDropsTheOldestAndCountsThem() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(503) // nothing goes out while they pile up
    let x = rig.exporter()
    for i in 0..<600 { await x.add([event(i)]) }
    #expect(await x.buffer.count == 500)
    #expect(await x.dropped == 100)
    #expect(await x.buffer.first?.attributes["mtr.count"] == .int(100), "the oldest 100 went")
    rig.clock.advance(86_400)
    rig.stub.answer(200)
    #expect(await x.flush() == .sent)
    #expect(await x.dropped == 0)
    let body = try #require(rig.stub.requests.last?.body)
    #expect(names(in: body).last == "mtr.telemetry.dropped")
    #expect(String(decoding: body, as: UTF8.self).contains(#"{"key":"mtr.count","value":{"intValue":"100"}}"#))
}

/// A 503 waits, then longer; a 429 waits as long as Retry-After says; a 400 drops the batch.
@Test func aServerErrorRetriesLaterAndABadRequestDropsTheBatch() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(503)
    let x = rig.exporter()
    await x.add([event(1)])
    let t0 = rig.clock.uptime
    #expect(await x.flush() == .retryLater)
    #expect(await x.nextAttempt == t0 + 60)
    #expect(await x.flush() == .skipped, "not before its time")
    #expect(rig.stub.requests.count == 1)
    rig.clock.advance(61)
    #expect(await x.flush() == .retryLater)
    #expect(await x.nextAttempt == rig.clock.uptime + 120, "twice as long")
    rig.clock.advance(121)
    rig.stub.answer(429, headers: ["Retry-After": "900"])
    #expect(await x.flush() == .retryLater)
    #expect(await x.nextAttempt == rig.clock.uptime + 900)
    rig.clock.advance(901)
    rig.stub.answer(400)
    #expect(await x.flush() == .dropped)
    #expect(await x.buffer.isEmpty)
    #expect(rig.stub.requests.count == 4)
}

/// The backoff stops growing at 6 h.
@Test func theBackoffStopsAtSixHours() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(500)
    let x = rig.exporter()
    await x.add([event(1)])
    for _ in 0..<12 {
        rig.clock.advance(7 * 3_600)
        _ = await x.flush()
    }
    #expect(await x.nextAttempt == rig.clock.uptime + 6 * 3_600)
}

/// A 401 (the key was deleted) stops all sends and clears the queue, until the app version
/// changes.
@Test func aRevokedKeyStopsSendingUntilTheVersionChanges() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(401)
    let x = rig.exporter()
    await x.add([event(1), event(2)])
    #expect(await x.flush() == .stopped)
    #expect(await x.stopped)
    #expect(await x.buffer.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: await x.queueURL.path))
    await x.add([event(3)])
    #expect(await x.buffer.isEmpty, "nothing is kept while stopped")
    let again = rig.exporter()
    #expect(await again.flush() == .stopped, "same version: still stopped")
    #expect(rig.stub.requests.count == 1)
    rig.stub.answer(200)
    let next = rig.exporter(version: "1.1.0")
    #expect(await !next.stopped, "a new version tries again")
    await next.add([event(4)])
    #expect(await next.flush() == .sent)
}

/// The requests: POST JSON to /v1/traces and /v1/logs, only to 127.0.0.1 here, with the key
/// header; the key never appears in a log line, and redaction hides it.
@Test func requestsGoToTheTwoPathsAndTheKeyIsNeverLogged() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(200)
    let x = rig.exporter()
    let lines = LockedLines()
    await Diag.$observer.withValue({ _, _, line in lines.append(line) }) {
        await x.add([event(1), ExportItem(span: try! spanRecord())])
        _ = await x.flush()
    }
    let reqs = rig.stub.requests
    #expect(Set(reqs.map { $0.url.lastPathComponent }) == ["traces", "logs"])
    #expect(reqs.allSatisfy { $0.url.host == "127.0.0.1" })
    #expect(reqs.allSatisfy { $0.headers["Content-Type"] == "application/json" && $0.headers["x-honeycomb-team"] == "secret-key-123" })
    #expect(!lines.all.contains { $0.contains("secret-key-123") })
    #expect(OTLPExporter.redacted(["x-honeycomb-team": "secret-key-123", "Content-Type": "application/json"])
            == ["x-honeycomb-team": "<redacted>", "Content-Type": "application/json"])
}

/// No exporter work runs on the main thread, also when called from the main actor.
@MainActor
@Test func noExporterWorkRunsOnTheMainThread() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(200)
    let x = rig.exporter()
    let flags = LockedLines()
    await x.setOnWork { flags.append($0 ? "main" : "other") }
    MainActor.assertIsolated() // called from the main thread
    await x.load()
    await x.add([event(1)])
    _ = await x.flush()
    #expect(!flags.all.isEmpty && !flags.all.contains("main"))
    #expect(!rig.stub.requests.contains { $0.onMain })
}

/// One trace batch and one log batch, as the OTLP/HTTP JSON bodies: frozen in Fixtures/.
@Test func theBodiesMatchTheGoldenFixtures() throws {
    var span = ExportItem(span: try spanRecord())
    span.traceID = "4bf92f3577b34da6a3ce929d0e0e4736"
    span.spanID = "00f067aa0ba902b7"
    span.parentID = nil
    span.start = 1_800_000_000_000_000_000
    span.end = 1_800_000_000_250_000_000
    let log = ExportItem(event: TelemetryRecord(event: .error, attributes: [
        .errorCode: .token(DiagCode.noCopyAnswer), .errorNumber: .int(302), .errorUserFixable: .bool(false),
        .updateFromVersion: .version(AppVersion(major: 1, minor: 2, patch: 0)),
    ], time: Date(timeIntervalSince1970: 1_800_000_000)))
    let resource = OTLP.resource([("service.name", "mathtype-revival"), ("service.version", "1.0.0")])
    let scope = OTLP.Scope(name: "mtr", version: "1.0.0")
    let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures")
    for (file, data) in [("traces.json", try OTLP.traces([span, log], resource: resource, scope: scope)),
                         ("logs.json", try OTLP.logs([span, log], resource: resource, scope: scope))] {
        let url = fixtures.appending(path: file)
        if ProcessInfo.processInfo.environment["MTR_UPDATE_FIXTURES"] == "1" { try data.write(to: url) }
        let golden = try Data(contentsOf: url)
        #expect(String(decoding: data, as: UTF8.self) == String(decoding: golden, as: UTF8.self), "\(file)")
    }
}

/// A span of 250 ms that ended with no copy answer.
private func spanRecord() throws -> SpanRecord {
    let sink = Capture()
    Flow.$sinkOverride.withValue(sink) { Flow.begin(.commit).end(outcome: .nothingInserted, error: .noCopyAnswer) }
    return try #require(sink.spans.first)
}

private final class Capture: FlowSink, @unchecked Sendable {
    private let lock = NSLock()
    private var s: [SpanRecord] = []
    func record(_ span: SpanRecord) { lock.withLock { s.append(span) } }
    var spans: [SpanRecord] { lock.withLock { s } }
}

final class LockedLines: @unchecked Sendable {
    private let lock = NSLock()
    private var l: [String] = []
    func append(_ s: String) { lock.withLock { l.append(s) } }
    var all: [String] { lock.withLock { l } }
}

/// #319: a span's attributes go out with it, next to its outcome and error code.
@Test func aSpansAttributesGoOutWithIt() throws {
    let sink = Capture()
    Flow.$sinkOverride.withValue(sink) {
        let open = Flow.begin(.open)
        open.setOpen(source: .hotKey, appActive: true)
        open.set(.openMode, .token(OpenMode.editAgain))
        open.setPages(version: AppVersion("16.0"), variant: .creatorStudio)
        open.endOpen(keysReplayed: 2)
    }
    let item = ExportItem(span: try #require(sink.spans.first))
    #expect(item.attributes["mtr.open.source"] == .string("hot_key"))
    #expect(item.attributes["mtr.open.mode"] == .string("edit_again"))
    #expect(item.attributes["mtr.app.active"] == .bool(true))
    #expect(item.attributes["mtr.pages.version"] == .string("16.0.0"))
    #expect(item.attributes["mtr.pages.variant"] == .string("creator_studio"))
    #expect(item.attributes["mtr.open.keys_replayed"] == .int(2))
    #expect(item.attributes["mtr.outcome"] == .string("ok"))
}

// #552: the clock of the Mac was wrong and goes back.

/// A wait is as long as it was, also when the clock goes back or forward in it.
@Test(arguments: [-3 * 86_400, -61, 3 * 86_400] as [TimeInterval])
func aWaitDoesNotChangeWithTheClock(_ change: TimeInterval) async {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(503, 200)
    let x = rig.exporter()
    await x.add([event(1, at: rig.clock.now)])
    #expect(await x.flush() == .retryLater)
    rig.clock.set(change)
    rig.clock.advance(59)
    #expect(await x.flush() == .skipped, "not before its time")
    rig.clock.advance(2)
    #expect(await x.flush() == .sent)
}

/// The real clock of the waits goes on.
@Test func theClockOfTheWaitsGoesForward() async throws {
    let first = OTLPExporter.uptime()
    try await Task.sleep(for: .milliseconds(20))
    let passed = OTLPExporter.uptime() - first
    #expect(passed >= 0.02 && passed < 60, "in seconds")
}

/// Events from the time when the clock was ahead are deleted after 7 days too, not 7 days after that time comes again.
/// They stay in their order, and a newer event with a right time does not change.
@Test func eventsWithATimeInTheFutureAreDeletedAfterSevenDays() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(503)
    let a = rig.exporter()
    await a.add([event(1, at: rig.clock.now), event(2, at: rig.clock.now.addingTimeInterval(100))])
    rig.clock.advance(100)
    rig.clock.set(-6 * 86_400)
    await a.flush()
    #expect(await a.buffer.map(\.end) == [ExportItem.nanos(rig.clock.now) - 100_000_000_000, ExportItem.nanos(rig.clock.now)])
    rig.clock.advance(86_400)
    await a.add([event(3, at: rig.clock.now)])
    // Also after a new start.
    let b = rig.exporter()
    await b.load()
    #expect(await counts(b) == [.int(1), .int(2), .int(3)])
    rig.clock.advance(6 * 86_400 + 1)
    await b.flush()
    #expect(await counts(b) == [.int(3)])
}

/// A second or two is no change of the clock: the time of the event stays.
@Test func aSmallStepOfTheClockChangesNoEvent() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(503)
    let x = rig.exporter()
    let item = event(1, at: rig.clock.now)
    await x.add([item])
    rig.clock.set(-2)
    await x.flush()
    #expect(await x.buffer == [item])
}
