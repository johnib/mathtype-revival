// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

/// The phase of the flow that runs: "commit.baseline", "open", or "idle" (#324). Made only
/// from `SpanName` and `FlowStep`, so it is a closed token.
public struct FlowPhase: Hashable, Sendable, TelemetryToken, DiagToken {
    public let rawValue: String
    public static let idle = FlowPhase(raw: "idle")
    private init(raw: String) { rawValue = raw }

    public init(_ span: SpanName, _ step: FlowStep?) {
        let name = span.rawValue.hasPrefix("mtr.") ? String(span.rawValue.dropFirst(4)) : span.rawValue
        rawValue = step.map { "\(name).\($0.rawValue)" } ?? name
    }

    /// Only the values `init(_:_:)` and `idle` make.
    public init?(rawValue: String) {
        if rawValue == "idle" { self = .idle; return }
        for span in SpanName.allCases {
            for step in [nil] + FlowStep.allCases.map(Optional.some) where FlowPhase(span, step).rawValue == rawValue {
                self = FlowPhase(span, step)
                return
            }
        }
        return nil
    }
}

/// Main-thread stall watchdog (#324): a timer on a queue of its own sends a ping to the main
/// run loop every `interval` seconds. A ping answered more than `threshold` seconds late is a
/// stall, reported once with its length and the flow phase while it lasted (`FlowPhases.active`,
/// read when the ping is `threshold` late). No stack is taken. Idle cost: one timer fire and
/// one main run loop block per interval.
public final class StallWatchdog: @unchecked Sendable {
    public struct Stall: Sendable, Equatable {
        public let ms: Int
        public let phase: FlowPhase
        public init(ms: Int, phase: FlowPhase) { (self.ms, self.phase) = (ms, phase) }
    }

    /// The app's watchdog: reports to the log, the local file and telemetry.
    public static let shared = StallWatchdog()

    private let interval: Double
    private let threshold: Duration
    private let report: @Sendable (Stall) -> Void
    private let phases: FlowPhases
    private let queue = DispatchQueue(label: "mtr.stall-watchdog", qos: .utility)
    // The state below is used on `queue` only.
    private var timer: DispatchSourceTimer?
    private var pingSent: ContinuousClock.Instant?
    private var stallPhase: FlowPhase?

    /// `phases`: where to read the flow phase (a test gives its own, #452).
    public init(interval: Double = 0.25, threshold: Double = 1.0, phases: FlowPhases = .shared,
                report: @escaping @Sendable (Stall) -> Void = StallWatchdog.record) {
        self.phases = phases
        self.interval = interval
        self.threshold = .milliseconds(Int(threshold * 1_000))
        self.report = report
    }

    public func start() {
        queue.sync {
            guard timer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(50))
            t.setEventHandler { [weak self] in self?.tick() }
            timer = t
            t.resume()
        }
    }

    public func stop() {
        queue.sync {
            timer?.cancel()
            timer = nil
            pingSent = nil
            stallPhase = nil
        }
    }

    private func tick() {
        let now = ContinuousClock.now
        if let sent = pingSent {
            // The main thread has not answered yet: note what it is doing once it is late.
            if stallPhase == nil, now - sent > threshold { stallPhase = phases.active }
            return
        }
        pingSent = now
        // On the main run loop in its common modes, not the main dispatch queue (#409): a modal
        // form run from a main-actor task (Report a Bug) keeps the main queue busy, so a
        // main-queue ping waited for the whole form, while the run loop (and the app) answered.
        // Code that really blocks the main thread still delays it.
        let main = CFRunLoopGetMain()
        CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            let answered = ContinuousClock.now
            self?.queue.async { self?.answered(at: answered) }
        }
        CFRunLoopWakeUp(main)
    }

    private func answered(at time: ContinuousClock.Instant) {
        guard timer != nil, let sent = pingSent else { return }
        pingSent = nil
        let late = time - sent
        let phase = stallPhase
        stallPhase = nil
        guard late > threshold else { return }
        report(Stall(ms: Int(late / .milliseconds(1)), phase: phase ?? phases.active))
    }

    /// Logs the stall (`.error`, so the local file keeps it) and records `mtr.stall`, which
    /// goes out only when the telemetry gate is open.
    public static func record(_ stall: Stall) {
        let bucket = DurationBucket(ms: Double(stall.ms))
        Diag.log(.app, .error, "main thread stall", fields: ["ms": .token(bucket), "phase": .token(stall.phase)])
        Telemetry.record(.stall, [.stallMs: .token(bucket), .stallPhase: .token(stall.phase)])
    }
}
