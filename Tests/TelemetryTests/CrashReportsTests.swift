// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import MetricKit
import Testing
@testable import Diagnostics
@testable import Telemetry

// #323: MetricKit crash and hang reports become mtr.crash / mtr.hang with numbers, a version,
// a stack hash and the frames of our binary only. Messages, paths, the pid, the region and
// other binaries' frames never leave the payload.

private let app = "F500E923-98F0-319C-8D99-0466194097A6"
private let ours: Set<String> = ["MathTypeRevival"]

private func fixture() throws -> Data {
    try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "Fixtures/metrickit-payload.json"))
}

private func events() throws -> [(TelemetryEvent, [TelemetryAttribute: TelemetryValue])] {
    CrashReports.diagnostics(fromPayloadJSON: try fixture()).map { CrashReports.event(for: $0, ourImages: ours) }
}

@Test func aCrashHasItsNumbersVersionAndOnlyOurFrames() throws {
    let crash = try #require(try events().first { $0.0 == .crash })
    let a = crash.1
    #expect(a[.crashExceptionType] == .int(6))
    #expect(a[.crashExceptionCode] == .int(0))
    #expect(a[.crashSignal] == .int(6))
    #expect(a[.crashAppVersion] == .version(AppVersion(major: 0, minor: 2, patch: 0)))
    // The attributed thread, top first, our binary only (as symbolicate.sh reads them).
    #expect(a[.stackTopFrames] == .frames([FrameRef(image: UUID(uuidString: app)!, offset: 790_332),
                                           FrameRef(image: UUID(uuidString: app)!, offset: 65_536)]))
    guard case .token(let hash)? = a[.stackHash] else { Issue.record("no stack hash"); return }
    #expect(hash.rawValue.count == 16)
    #expect(Set(a.keys) == [.crashExceptionType, .crashExceptionCode, .crashSignal, .crashAppVersion,
                            .stackHash, .stackTopFrames])
}

@Test func aHangHasItsLengthAndFrames() throws {
    let hang = try #require(try events().first { $0.0 == .hang })
    #expect(hang.1[.hangMs] == .int(2_500))
    #expect(hang.1[.stackTopFrames] == .frames([FrameRef(image: UUID(uuidString: app)!, offset: 1_234)]))
    #expect(hang.1[.crashAppVersion] == .version(AppVersion(major: 0, minor: 2, patch: 0)))
}

/// The acceptance fixture: a test text in composedMessage (and the format string, arguments,
/// termination reason) and a home path as another binary's name. No event value holds them.
@Test func noMessageNoPathNoPidNoRegionInTheEvents() throws {
    #expect(try events().count == 2)
    let text = try events().flatMap { $0.1.values }.flatMap { value -> [String] in
        switch ExportItem.Value(value) {
        case .string(let s): [s]
        case .strings(let a): a
        case .int(let i): [String(i)]
        default: []
        }
    }.joined(separator: "\n")
    for secret in ["TEST-SECRET", "/Users/", "someone", "Thesis", "Plugin", "4242", "IL", "Namespace"] {
        #expect(!text.contains(secret), "\(secret) went into an event")
    }
}

@Test func theStackHashGroupsTheSameFrames() throws {
    let raw = CrashReports.diagnostics(fromPayloadJSON: try fixture())
    let a = CrashReports.event(for: raw[0], ourImages: ours).1[.stackHash]
    #expect(a == CrashReports.event(for: raw[0], ourImages: ours).1[.stackHash])
    #expect(a != CrashReports.event(for: raw[1], ourImages: ours).1[.stackHash])
}

/// Each payload is kept locally (last 20), with no consent; events go nowhere then.
@Test func payloadsAreKeptLocallyAndNothingIsSentWithoutConsent() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "mtr-metrickit-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let text = String(decoding: try fixture(), as: UTF8.self)
    Telemetry.$sinkOverride.withValue(NoopSink()) {
        for n in 0..<(CrashReports.keepLimit + 3) {
            let payload = text.replacingOccurrences(of: "\"pid\": 4242", with: "\"pid\": \(n)") // not the same crash
            CrashReports.handle(payloadJSON: Data(payload.utf8), folder: folder, ourImages: ours)
        }
    }
    let kept = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    #expect(kept.count == CrashReports.keepLimit)
    #expect(kept.allSatisfy { $0.pathExtension == "json" })
}

@Test func withAnOpenGateTheEventsGoToTheSink() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "mtr-metrickit-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let sink = Spy()
    Telemetry.$sinkOverride.withValue(sink) {
        CrashReports.handle(payloadJSON: try! fixture(), folder: folder, ourImages: ours)
    }
    Telemetry.flush()
    #expect(sink.all.map(\.event).sorted { $0.rawValue < $1.rawValue } == [.crash, .hang])
}

/// MTRDebugCrash forces a crash only in a dev build, once.
@Test func theDebugCrashIsForDevBuildsOnlyAndOnce() {
    let d = UserDefaults(suiteName: "mtr-debug-crash-\(UUID().uuidString)")!
    d.set(true, forKey: CrashReports.debugCrashKey)
    #expect(!CrashReports.takeDebugCrash(channel: .release, defaults: d))
    #expect(CrashReports.takeDebugCrash(channel: .dev, defaults: d))
    #expect(!CrashReports.takeDebugCrash(channel: .dev, defaults: d), "the key is cleared, so the relaunch runs")
}

private final class Spy: TelemetrySink, @unchecked Sendable {
    private let lock = NSLock()
    private var events: [TelemetryRecord] = []
    var isEnabled: Bool { true }
    func deliver(_ records: [TelemetryRecord]) { lock.withLock { events += records } }
    func record(_ span: SpanRecord) {}
    var all: [TelemetryRecord] { lock.withLock { events } }
}

/// #323: the daily metric payload: the launch time (the count-weighted middle of the
/// time-to-first-draw buckets) and the number of hangs, with the app version.
@Test func dailyMetricsHaveTheLaunchTimeAndTheHangCount() {
    let daily = DailyMetrics(launch: [.init(lowerMs: 100, upperMs: 200, count: 3), .init(lowerMs: 400, upperMs: 600, count: 1)],
                             hangs: [.init(lowerMs: 250, upperMs: 500, count: 2), .init(lowerMs: 1_000, upperMs: 2_000, count: 1)],
                             appVersion: "0.2.0")
    let (event, a) = CrashReports.event(for: daily)
    #expect(event == .dailyMetrics)
    #expect(a[.dailyLaunchMs] == .int(237)) // (150*3 + 500) / 4 = 237.5, rounded down
    #expect(a[.dailyHangCount] == .int(3))
    #expect(a[.dailyAppVersion] == .version(AppVersion(major: 0, minor: 2, patch: 0)))
    // No launches: no launch time; a version that is not numbers: none.
    let empty = CrashReports.event(for: DailyMetrics(launch: [], hangs: [], appVersion: "dev build")).1
    #expect(empty[.dailyLaunchMs] == nil)
    #expect(empty[.dailyHangCount] == .int(0))
    #expect(empty[.dailyAppVersion] == nil)
}

/// #328: Copy Diagnostics lists the kept payloads, newest first, with numbers only: no
/// message, path, binary name, pid or region.
@Test func keptPayloadsHaveShortSummaries() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "mtr-mk-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try fixture().write(to: folder.appending(path: "1766350800000-aaaaaaaa.json")) // 2025-12-21 21:00 UTC
    try Data("{}".utf8).write(to: folder.appending(path: "1766354400000-bbbbbbbb.json"))
    let lines = CrashReports.summaries(folder: folder, ourImages: ours)
    #expect(lines.count == 2)
    #expect(lines[0] == "2025-12-21 22:00 UTC: a report with no crash or hang this app reads")
    #expect(lines[1].hasPrefix("2025-12-21 21:00 UTC: crash, exception type 6, code 0, signal 6, app 0.2.0"))
    #expect(lines[1].contains("; hang, "))
    let text = lines.joined(separator: "\n")
    for secret in ["TEST-SECRET", "/Users/", "someone", "Thesis", "Plugin", "4242", "libswift", "MathTypeRevival"] {
        #expect(!text.contains(secret), "\(secret) went into the summary")
    }
    #expect(CrashReports.summaries(folder: folder.appending(path: "none")).isEmpty)
}

/// #509: macOS 27 gives a `DiagnosticReport`, whose JSON has other keys than the payload before it.
/// The app keeps that JSON, and Copy Diagnostics must read it: the crash with its time and version,
/// and nothing of its messages, paths, names, pid or region.
@Test func aCrashReportOfMacOS27HasASummary() throws {
    guard #available(macOS 27.0, *) else { return }
    let folder = FileManager.default.temporaryDirectory.appending(path: "mtr-mk27-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let json = String(decoding: try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "Fixtures/diagnostic-report-crash.json")), as: UTF8.self)
    func report(_ s: String) throws -> DiagnosticReport { try JSONDecoder().decode(DiagnosticReport.self, from: Data(s.utf8)) }
    let sink = Spy()
    try Telemetry.$sinkOverride.withValue(sink) {
        CrashReports.handle(report: try report(json), folder: folder, ourImages: ours)
    }
    Telemetry.flush()
    #expect(sink.all.map(\.event) == [.crash])
    // The app was opened again an hour after the crash, and got the report then: the time of the crash.
    let kept = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
    try FileManager.default.moveItem(at: kept, to: folder.appending(path: "1797955200000-aaaaaaaa.json"))
    #expect(CrashReports.summaries(folder: folder, ourImages: ours)
            == ["2026-12-22 15:00 UTC: crash, exception type 6, code 0, signal 6, app 0.2.0, 2 frames of ours"])

    // A hang; and a report with no usable time (2001): the time when it came is shown.
    let hang = json.replacingOccurrences(of: "\"crashDiagnostic\": {", with: "\"hangDiagnostic\": {\"hangDuration\": {\"value\": 2.5, \"unit\": \"s\"},")
        .replacingOccurrences(of: "819644400", with: "0")
    Telemetry.$sinkOverride.withValue(NoopSink()) {
        try! CrashReports.handle(report: report(hang), folder: folder, ourImages: ours)
    }
    let lines = CrashReports.summaries(folder: folder, ourImages: ours)
    #expect(lines.filter { $0.hasSuffix("UTC: hang, 2500 ms, app 0.2.0, 2 frames of ours") && !$0.hasPrefix("2001") }.count == 1, "\(lines)")

    // PRIVACY.md: crash and hang reports only. Others do not take their place.
    let second = "{\"value\": 1, \"unit\": \"s\"}"
    let cpu = json.replacingOccurrences(of: "\"crashDiagnostic\": {", with:
        "\"cpuExceptionDiagnostic\": {\"totalCPUTime\": \(second), \"totalSampledTime\": \(second),")
    CrashReports.handle(report: try report(cpu), folder: folder, ourImages: ours)
    #expect(CrashReports.summaries(folder: folder, ourImages: ours).count == 2)
}

/// MetricKit does not say that it gives a report one time only: the same one again is not kept
/// or recorded again.
@Test func theSameReportAgainIsNotRecordedAgain() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "mtr-again-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let sink = Spy()
    try Telemetry.$sinkOverride.withValue(sink) {
        for _ in 0..<2 { CrashReports.handle(payloadJSON: try fixture(), folder: folder, ourImages: ours) }
    }
    Telemetry.flush()
    #expect(sink.all.filter { $0.event == .crash }.count == 1)
    #expect(CrashReports.summaries(folder: folder, ourImages: ours).count == 1)
}
