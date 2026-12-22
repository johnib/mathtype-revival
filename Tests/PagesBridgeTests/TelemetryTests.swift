// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import os
import Testing
@testable import Diagnostics
@testable import PagesBridge

/// Keeps what it is given (tests).
final class FakeSink: TelemetrySink, @unchecked Sendable {
    private let lock = NSLock()
    private var events: [TelemetryRecord] = []
    private var spanRecords: [SpanRecord] = []
    var isEnabled: Bool { true }
    func deliver(_ records: [TelemetryRecord]) { lock.withLock { events += records } }
    func record(_ span: SpanRecord) { lock.withLock { spanRecords.append(span) } }
    var all: [TelemetryRecord] { lock.withLock { events } }
}

/// #313: an event goes to the sink with its closed attributes, off the caller's thread.
@Test func anEventGoesToTheSinkWithItsAttributes() {
    let sink = FakeSink()
    Telemetry.$sinkOverride.withValue(sink) {
        Telemetry.record(.error, [.errorCode: .token(DiagCode.noCopyAnswer), .errorNumber: .int(302),
                                  .errorUserFixable: .bool(false), .axStep: .token(AXStep.insertButton),
                                  .durationBucket: .token(DurationBucket(ms: 420))])
    }
    Telemetry.flush()
    let r = try? #require(sink.all.first)
    #expect(sink.all.count == 1)
    #expect(r?.event == .error)
    #expect(r?.attributes[.errorCode] == .token(DiagCode.noCopyAnswer))
    #expect(r?.attributes[.axStep] == .token(AXStep.insertButton))
    #expect(r?.attributes[.durationBucket] == .token(DurationBucket.under500))
    #expect(r?.attributes[.errorCode] != .token(FlowOutcome.ok), "a token is its type and its value")
}

/// The tests that read or replace the sinks of the whole process: one at a time.
@Suite(.serialized)
struct ProcessWideSinkTests {
    /// By default nothing is kept and nothing goes anywhere.
    @Test func theDefaultSinkDoesNothing() {
        #expect(Telemetry.sink is NoopSink)
        #expect(!NoopSink().isEnabled)
    }

    /// The sink also gets the ended spans of the flows (#311).
    @Test func installingASinkAlsoTakesTheFlows() {
        let saved = Telemetry.sink
        defer { Telemetry.sink = saved }
        let sink = FakeSink()
        Telemetry.sink = sink
        #expect(Flow.sink as AnyObject === sink)
    }

    /// A flow may begin on any thread while the user turns telemetry on or off: replacing the
    /// sink there is no data race (it crashed in `FakeSink.record`).
    @Test func theSinkCanBeReplacedWhileFlowsBeginAndEnd() {
        let saved = Flow.sink
        defer { Flow.sink = saved }
        let running = OSAllocatedUnfairLock(initialState: 4)
        DispatchQueue.concurrentPerform(iterations: 5) { i in
            if i == 0 {
                // Each new sink takes the last reference to the one before.
                while running.withLock({ $0 > 0 }) { Flow.sink = FakeSink() }
            } else {
                for _ in 0..<2_000 { Flow.begin(.commit).end() }
                running.withLock { $0 -= 1 }
            }
        }
    }
}

/// 10,000 events from the main actor cost less than 1 ms each on average: no I/O there.
@MainActor
@Test func recordingIsCheapOnTheMainActor() {
    let sink = FakeSink()
    let start = ContinuousClock.now
    Telemetry.$sinkOverride.withValue(sink) {
        for i in 0..<10_000 { Telemetry.record(.exportCopied, [.count: .int(Telemetry.count(i))]) }
    }
    let each = (ContinuousClock.now - start) / 10_000
    Telemetry.flush()
    #expect(each < .milliseconds(1))
    // At most 1,000 wait for the sink at a time (older ones are dropped), so some or all arrive.
    #expect((1_000...10_000).contains(sink.all.count))
}

/// The names: ours under `mtr.`, or a standard OpenTelemetry key.
@Test func theCatalogueIsClosedAndNamespaced() {
    #expect(TelemetryEvent.allCases.allSatisfy { $0.rawValue.hasPrefix("mtr.") })
    let otel: Set<String> = ["error.type"]
    #expect(TelemetryAttribute.allCases.allSatisfy { $0.rawValue.hasPrefix("mtr.") || otel.contains($0.rawValue) })
    #expect(Set(TelemetryAttribute.allCases.map(\.rawValue)).count == TelemetryAttribute.allCases.count)
}

/// Values are ranges, never exact: durations by edge, counts capped at 50, sizes by class.
@Test func bucketsHideTheExactValue() {
    #expect(DurationBucket(ms: 0) == .under50)
    #expect(DurationBucket(ms: 49.9) == .under50)
    #expect(DurationBucket(ms: 50) == .under100)
    #expect(DurationBucket(ms: 9_999) == .under10000)
    #expect(DurationBucket(ms: 10_000) == .over10000)
    #expect(DurationBucket.allCases.count == DurationBucket.edges.count + 1)
    #expect(Telemetry.count(-3) == 0 && Telemetry.count(7) == 7 && Telemetry.count(51) == 50)
    #expect([0, 3, 4, 15, 16, 50, 51, 500].map { SizeClass($0) } == [.xs, .xs, .s, .s, .m, .m, .l, .l])
    #expect(AppVersion("1.2.3")?.description == "1.2.3")
    #expect(AppVersion("1.2") == AppVersion(major: 1, minor: 2, patch: 0))
    #expect(AppVersion("1.2.x") == nil && AppVersion("") == nil)
}

/// The `mtr` CLI never records or sends: it does not link Diagnostics (where the sink is)
/// nor any telemetry target.
@Test func theCLIDoesNotLinkTheSink() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let package = try String(contentsOf: root.appending(path: "Package.swift"), encoding: .utf8)
    let decl = try #require(package.range(of: #"\.executableTarget\(\s*name: "mtr"[^)]*\)"#, options: .regularExpression))
    let mtr = package[decl]
    #expect(mtr.contains("MathCore"), "found the mtr target")
    for module in ["Diagnostics", "Telemetry", "EditorUI", "PagesBridge"] { #expect(!mtr.contains(module), "mtr links \(module)") }
}
