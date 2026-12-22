// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import os

/// W3C trace ID: 16 random bytes.
public struct TraceID: Hashable, Sendable, CustomStringConvertible {
    public let hex: String
    init() { hex = randomHex(bytes: 16) }
    /// The first 8 hex characters, for log lines.
    public var short: String { String(hex.prefix(8)) }
    public var description: String { hex }
}

/// W3C span ID: 8 random bytes.
public struct SpanID: Hashable, Sendable, CustomStringConvertible {
    public let hex: String
    init() { hex = randomHex(bytes: 8) }
    public var description: String { hex }
}

private func randomHex(bytes: Int) -> String {
    (0..<bytes).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
}

/// The user flows traced (#311): one root span each.
public enum SpanName: String, CaseIterable, Sendable, DiagToken {
    case open = "mtr.open"
    case editAgainRead = "mtr.edit_again.read"
    case documentName = "mtr.document_name"
    case commit = "mtr.commit"
    case remove = "mtr.remove"
    case nativeInsert = "mtr.native_insert"
    case testInsert = "mtr.test_insert"
    case baselineShift = "mtr.baseline_shift"
    // The native insert's dialog steps (#321).
    case nativeOpenDialog = "mtr.native.open_dialog"
    case nativeFillText = "mtr.native.fill_text"
    case nativePressInsert = "mtr.native.press_insert"
    /// The alert for a failed flow, in that flow's trace (#321).
    case alert = "mtr.alert"

    var category: Diag.Category {
        switch self {
        case .open, .editAgainRead, .documentName: .open
        case .commit, .remove, .testInsert, .alert: .commit
        case .nativeInsert, .nativeOpenDialog, .nativeFillText, .nativePressInsert: .native
        case .baselineShift: .baseline
        }
    }
}

/// The steps of a commit (#311).
public enum FlowStep: String, CaseIterable, Sendable, DiagToken {
    case front, select, caret, paste, `default`
    case selectPicture = "select_picture"
    case baseline
}

/// Where a flow is: its trace, its span and its current step. Task-local, so the work a flow
/// starts carries it (`Flow.current`).
public struct FlowContext: Sendable, Equatable {
    public let traceID: TraceID
    public let spanID: SpanID
    public let phase: String?
}

/// One ended span, for a `FlowSink`. Only closed names, IDs, times and codes.
public struct SpanRecord: Sendable, Equatable {
    public let name: String
    public let traceID: TraceID
    public let spanID: SpanID
    public let parentID: SpanID?
    public let start: Date
    public let duration: Duration
    public let outcome: FlowOutcome
    public let error: DiagCode?
    /// The span's attributes (#319-#321): closed keys and values only, like events.
    public var attributes: [TelemetryAttribute: TelemetryValue] = [:]
}

/// Receives each ended span (telemetry, the local file). The default does nothing.
public protocol FlowSink: Sendable {
    func record(_ span: SpanRecord)
}

public struct NoFlowSink: FlowSink {
    public init() {}
    public func record(_ span: SpanRecord) {}
}

/// An error that knows its code and outcome (`PagesBridgeError`, `PictureNotMade`).
public protocol DiagnosableError: Error {
    var code: DiagCode { get }
    var outcome: FlowOutcome { get }
}

/// A span of a flow: a root (`Flow.begin`), a child, or a step of one. Each begin and end
/// is an os_signpost interval (Instruments), a log line with the trace, and a `SpanRecord`.
public final class Span: @unchecked Sendable {
    public let name: String
    public let traceID: TraceID
    public let spanID: SpanID
    public let parentID: SpanID?
    let category: Diag.Category
    /// The name as a log field: a token of a closed enum.
    let field: DiagValue
    let sink: any FlowSink
    private let file = Diag.currentFile
    private let startDate = Date()
    private let start = ContinuousClock.now
    private let signpost: OSSignpostIntervalState
    private let signpostName: StaticString
    private let lock = NSLock()
    private var currentStep: (step: FlowStep, span: Span)?
    /// A root flow's name: its phase is what the stall watchdog reports (#324).
    var rootName: SpanName?
    /// Where a root flow keeps its phase (`FlowPhases.shared`, or a test's own, #452).
    var phases: FlowPhases?
    private var steps: [(String, Int)] = []
    private var ended = false
    private var attributes: [TelemetryAttribute: TelemetryValue] = [:]

    init(name: String, field: DiagValue, signpostName: StaticString, category: Diag.Category, traceID: TraceID,
         parent: SpanID?, sink: any FlowSink) {
        self.name = name
        self.field = field
        self.signpostName = signpostName
        self.category = category
        self.traceID = traceID
        spanID = SpanID()
        parentID = parent
        self.sink = sink
        signpost = Flow.signposter.beginInterval(signpostName, id: Flow.signposter.makeSignpostID(),
                                                 "\(traceID.short, privacy: .public)")
    }

    public var context: FlowContext {
        FlowContext(traceID: traceID, spanID: spanID, phase: lock.withLock { currentStep?.step.rawValue })
    }

    /// Sets an attribute; it goes out with the span when it ends. A set after the end is
    /// ignored.
    public func set(_ key: TelemetryAttribute, _ value: TelemetryValue) {
        lock.withLock { if !ended { attributes[key] = value } }
    }

    /// The attributes set so far (tests, the alert reference).
    public var currentAttributes: [TelemetryAttribute: TelemetryValue] { lock.withLock { attributes } }

    /// Time since the span began.
    public var elapsed: Duration { ContinuousClock.now - start }

    /// A child span in this trace.
    public func child(_ name: SpanName) -> Span {
        let s = Span(name: name.rawValue, field: .token(name), signpostName: name.signpostName,
                     category: name.category, traceID: traceID, parent: spanID, sink: sink)
        Diag.log(name.category, .info, "flow begin", fields: ["span": .token(name), "trace": .trace(traceID)])
        return s
    }

    /// Ends the current step (if any) and starts `next` (nil: no next step).
    public func step(_ next: FlowStep?) {
        let (done, at) = lock.withLock { () -> (Span?, Int) in
            let d = currentStep?.span
            if let c = currentStep {
                steps.append((c.step.rawValue, Int((ContinuousClock.now - c.span.start) / .milliseconds(1))))
            }
            currentStep = nil
            return (d, steps.count)
        }
        done?.finish(outcome: .ok, error: nil)
        guard let next else { return }
        let s = Span(name: next.rawValue, field: .token(next), signpostName: next.signpostName,
                     category: category, traceID: traceID, parent: spanID, sink: sink)
        lock.withLock { currentStep = (next, s) }
        if let rootName { phases?.set(of: spanID, FlowPhase(rootName, next)) }
        Diag.log(category, .info, "flow step",
                 fields: ["span": field, "step": .token(next), "n": .int(at + 1), "trace": .trace(traceID)])
    }

    /// Ends the current step with the outcome and code of `error`: the step that failed
    /// carries its own outcome (#320). The next `step` or `end` starts from no step.
    public func failStep(_ error: Error) {
        let done = lock.withLock { () -> Span? in
            let d = currentStep?.span
            if let c = currentStep {
                steps.append((c.step.rawValue, Int((ContinuousClock.now - c.span.start) / .milliseconds(1))))
            }
            currentStep = nil
            return d
        }
        let e = error as? DiagnosableError
        done?.finish(outcome: e?.outcome ?? (error is CancellationError ? .cancelled : .nothingInserted),
                     error: e?.code ?? .unknown)
    }

    /// The step times, as the commit's log line has them: "front 40, select 120, ..., total 900".
    public var stepTimes: String {
        let total = Int((ContinuousClock.now - start) / .milliseconds(1))
        return (lock.withLock { steps }.map { "\($0.0) \($0.1)" } + ["total \(total)"]).joined(separator: ", ")
    }

    /// Ends the span (and its open step). Only the first end counts.
    public func end(outcome: FlowOutcome = .ok, error: DiagCode? = nil) {
        step(nil)
        guard finish(outcome: outcome, error: error) else { return }
        if rootName != nil { phases?.set(of: spanID, nil) }
        Diag.log(category, outcome == .ok ? .notice : .error, "flow end",
                 fields: ["span": field, "outcome": .token(outcome), "trace": .trace(traceID)])
    }

    /// Ends the span with the outcome and code of `error` (ok when nil).
    public func end(error: Error?) {
        guard let error else { return end() }
        let e = error as? DiagnosableError
        end(outcome: e?.outcome ?? (error is CancellationError ? .cancelled : .nothingInserted),
            error: e?.code ?? .unknown)
    }

    @discardableResult
    private func finish(outcome: FlowOutcome, error: DiagCode?) -> Bool {
        let (first, attrs) = lock.withLock { () -> (Bool, [TelemetryAttribute: TelemetryValue]) in
            defer { ended = true }
            return (!ended, attributes)
        }
        guard first else { return false }
        Flow.signposter.endInterval(signpostName, signpost)
        let record = SpanRecord(name: name, traceID: traceID, spanID: spanID, parentID: parentID, start: startDate,
                                duration: ContinuousClock.now - start, outcome: outcome, error: error,
                                attributes: attrs)
        sink.record(record)
        file?.record(record)
        return true
    }
}

/// Flow traces (#311).
public enum Flow {
    static let signposter = OSSignposter(subsystem: Diag.subsystem, category: "flow")

    /// The span the running work belongs to.
    @TaskLocal public static var current: Span?
    /// A sink for the flows begun in this task (tests).
    @TaskLocal public static var sinkOverride: (any FlowSink)?
    private static let sinkLock = OSAllocatedUnfairLock<any FlowSink>(initialState: NoFlowSink())
    /// Where ended spans go. `Telemetry.sink` sets it at launch and when the user turns telemetry
    /// on or off, while flows may begin on other threads.
    public static var sink: any FlowSink {
        get { sinkLock.withLock { $0 } }
        set { sinkLock.withLock { $0 = newValue } }
    }

    public static var context: FlowContext? { current?.context }

    /// A new root span: a new trace.
    public static func begin(_ name: SpanName) -> Span {
        let trace = TraceID()
        let s = Span(name: name.rawValue, field: .token(name), signpostName: name.signpostName,
                     category: name.category, traceID: trace, parent: nil, sink: sinkOverride ?? sink)
        s.rootName = name
        s.phases = phasesOverride ?? .shared
        s.phases?.set(of: s.spanID, FlowPhase(name, nil))
        Diag.log(name.category, .notice, "flow begin", fields: ["span": .token(name), "trace": .trace(trace)])
        return s
    }

    /// The same for async work.
    public static func child<T>(_ name: SpanName, isolation: isolated (any Actor)? = #isolation,
                                _ body: () async throws -> T) async rethrows -> T {
        guard let span = current?.child(name) else { return try await body() }
        do {
            let v = try await $current.withValue(span, operation: body, isolation: isolation)
            span.end()
            return v
        } catch {
            span.end(error: error)
            throw error
        }
    }

    /// Where the root flows begun in this task keep their phases (tests, #452).
    @TaskLocal public static var phasesOverride: FlowPhases?

    /// The phase of the newest root flow that runs, or `idle` (`FlowPhases.shared`).
    public static var activePhase: FlowPhase { FlowPhases.shared.active }

    /// Runs `body` in a child span of the current one (none: just runs it).
    public static func child<T>(_ name: SpanName, _ body: () throws -> T) rethrows -> T {
        guard let span = current?.child(name) else { return try body() }
        do {
            let v = try $current.withValue(span) { try body() }
            span.end()
            return v
        } catch {
            span.end(error: error)
            throw error
        }
    }
}

extension SpanName {
    var signpostName: StaticString {
        switch self {
        case .open: "mtr.open"
        case .editAgainRead: "mtr.edit_again.read"
        case .documentName: "mtr.document_name"
        case .commit: "mtr.commit"
        case .remove: "mtr.remove"
        case .nativeInsert: "mtr.native_insert"
        case .testInsert: "mtr.test_insert"
        case .baselineShift: "mtr.baseline_shift"
        case .nativeOpenDialog: "mtr.native.open_dialog"
        case .nativeFillText: "mtr.native.fill_text"
        case .nativePressInsert: "mtr.native.press_insert"
        case .alert: "mtr.alert"
        }
    }
}

extension FlowStep {
    var signpostName: StaticString {
        switch self {
        case .front: "front"
        case .select: "select"
        case .caret: "caret"
        case .paste: "paste"
        case .default: "default"
        case .selectPicture: "select_picture"
        case .baseline: "baseline"
        }
    }
}

/// The phases of the root flows that run, oldest first (#324): what the main thread is doing,
/// for the stall watchdog, which reads it from its own thread. The app uses `shared`; a test
/// gives its flows (`Flow.$phasesOverride`) and its watchdog a list of their own (#452).
public final class FlowPhases: @unchecked Sendable {
    public static let shared = FlowPhases()
    private let list = OSAllocatedUnfairLock<[(SpanID, FlowPhase)]>(initialState: [])

    public init() {}

    /// The phase of the newest root flow that runs, or `idle`.
    public var active: FlowPhase { list.withLock { $0.last?.1 ?? .idle } }

    /// Sets (nil: removes) the phase of root flow `id`.
    func set(of id: SpanID, _ phase: FlowPhase?) {
        list.withLock { list in
            if let i = list.firstIndex(where: { $0.0 == id }) {
                if let phase { list[i].1 = phase } else { list.remove(at: i) }
            } else if let phase {
                list.append((id, phase))
            }
        }
    }
}
