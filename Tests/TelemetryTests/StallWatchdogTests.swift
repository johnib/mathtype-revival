import Foundation
import Testing
@testable import Diagnostics

// #324: a watchdog pings the main queue; a ping more than 1 s late is a stall, recorded with
// its duration bucket and the phase of the flow that held the main thread. No stack.

/// What a watchdog reported (tests).
private final class Stalls: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [StallWatchdog.Stall] = []
    func add(_ s: StallWatchdog.Stall) { lock.withLock { items.append(s) } }
    var all: [StallWatchdog.Stall] { lock.withLock { items } }
}

/// Blocks the main thread, as a synchronous AX wait does.
@MainActor
private func blockMain(_ seconds: Double) { usleep(useconds_t(seconds * 1_000_000)) }

/// Lets the main queue run for `seconds` (the watchdog's pings are answered there).
@MainActor
private func runMain(_ seconds: Double) async {
    try? await Task.sleep(for: .seconds(seconds))
}

/// One at a time: each test blocks or watches the one main thread.
@Suite(.serialized) struct MainThreadStallTests {}

extension MainThreadStallTests {

@MainActor
@Test(.timeLimit(.minutes(1)))
func blockingTheMainThreadInAKnownPhaseRecordsOneStall() async {
    let stalls = Stalls()
    let watchdog = StallWatchdog(interval: 0.25, threshold: 1.0) { stalls.add($0) }
    watchdog.start()
    defer { watchdog.stop() }
    await runMain(0.6) // pings answered in time
    let flow = Flow.begin(.commit)
    flow.step(.baseline)
    blockMain(1.5) // an AX wait on the main thread
    flow.end()
    await runMain(0.8) // the late ping is answered; the watchdog reports it
    #expect(stalls.all.count == 1)
    let s = stalls.all.first
    #expect(s?.phase.rawValue == "commit.baseline")
    #expect((s?.ms ?? 0) >= 1_000)
    #expect((s?.ms ?? 0) < 5_000)
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func aStallOutsideAFlowIsIdle() async {
    let stalls = Stalls()
    let watchdog = StallWatchdog(interval: 0.25, threshold: 1.0) { stalls.add($0) }
    watchdog.start()
    defer { watchdog.stop() }
    await runMain(0.4)
    blockMain(1.3)
    await runMain(0.8)
    #expect(stalls.all.map(\.phase.rawValue) == ["idle"])
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func aFreeMainThreadHasNoStall() async {
    let stalls = Stalls()
    let watchdog = StallWatchdog(interval: 0.25, threshold: 1.0) { stalls.add($0) }
    watchdog.start()
    await runMain(1.5)
    watchdog.stop()
    #expect(stalls.all.isEmpty)
}

}

/// The record: `mtr.stall` with a duration bucket and the phase token, and a kept log line.
@Test func aStallIsRecordedAndLoggedWithItsBucketAndPhase() {
    let sink = SpySink()
    let lines = Lines()
    Telemetry.$sinkOverride.withValue(sink) {
        Diag.$observer.withValue({ _, level, line in lines.add("\(level.rawValue) \(line)") }) {
            StallWatchdog.record(StallWatchdog.Stall(ms: 1_640, phase: FlowPhase(.commit, .baseline)))
        }
    }
    Telemetry.flush()
    #expect(sink.all.count == 1)
    #expect(sink.all.first?.event == .stall)
    #expect(sink.all.first?.attributes[.stallMs] == .token(DurationBucket.under2500))
    #expect(sink.all.first?.attributes[.stallPhase] == .token(FlowPhase(.commit, .baseline)))
    #expect(lines.all == ["error main thread stall ms=1000_2500 phase=commit.baseline"])
}

@Test func phaseTokensAreClosed() {
    #expect(FlowPhase.idle.rawValue == "idle")
    #expect(FlowPhase(.commit, nil).rawValue == "commit")
    #expect(FlowPhase(.nativeInsert, .paste).rawValue == "native_insert.paste")
    #expect(FlowPhase(rawValue: "commit.baseline") == FlowPhase(.commit, .baseline))
    #expect(FlowPhase(rawValue: "free text") == nil)
}

private final class SpySink: TelemetrySink, @unchecked Sendable {
    private let lock = NSLock()
    private var events: [TelemetryRecord] = []
    var isEnabled: Bool { true }
    func deliver(_ records: [TelemetryRecord]) { lock.withLock { events += records } }
    func record(_ span: SpanRecord) {}
    var all: [TelemetryRecord] { lock.withLock { events } }
}

private final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ s: String) { lock.withLock { items.append(s) } }
    var all: [String] { lock.withLock { items } }
}

/// The idle cost (#324 asks for under 0.1% CPU): the process CPU time over 20 s with the
/// watchdog, minus 20 s without. Runs only with MTR_MEASURE_WATCHDOG=1 and alone
/// (`swift test --filter watchdogIdleCPU`), because other tests use the CPU too.
@Test(.enabled(if: ProcessInfo.processInfo.environment["MTR_MEASURE_WATCHDOG"] == "1"),
      .timeLimit(.minutes(2)))
func watchdogIdleCPU() async {
    func cpuSeconds() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }
    let seconds = 20.0
    let quiet0 = cpuSeconds()
    try? await Task.sleep(for: .seconds(seconds))
    let quiet = cpuSeconds() - quiet0
    let watchdog = StallWatchdog { _ in }
    watchdog.start()
    let busy0 = cpuSeconds()
    try? await Task.sleep(for: .seconds(seconds))
    let busy = cpuSeconds() - busy0
    watchdog.stop()
    let percent = (busy - quiet) / seconds * 100
    print("watchdog idle CPU: \(String(format: "%.4f", percent))% (with \(busy) s, without \(quiet) s, over \(seconds) s)")
    #expect(percent < 0.1)
}
