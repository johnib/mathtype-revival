// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import Foundation

/// One queued span or event (#315): what the exporter keeps in memory and on disk. Built
/// only from `SpanRecord` and `TelemetryRecord`, so it holds closed names and values only.
struct ExportItem: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case span, log }
    enum Value: Codable, Equatable, Sendable {
        case int(Int), double(Double), bool(Bool), string(String), strings([String])
    }

    var kind: Kind
    var name: String
    /// Unix nanoseconds.
    var start: UInt64
    var end: UInt64
    var traceID: String?
    var spanID: String?
    var parentID: String?
    var error: Bool
    var attributes: [String: Value]

    static func nanos(_ d: Date) -> UInt64 { UInt64(max(0, d.timeIntervalSince1970) * 1_000_000_000) }

    init(span s: SpanRecord) {
        kind = .span
        name = s.name
        start = Self.nanos(s.start)
        end = start + UInt64(max(0, Double(s.duration.components.seconds) * 1e9 + Double(s.duration.components.attoseconds) / 1e9))
        traceID = s.traceID.hex
        spanID = s.spanID.hex
        parentID = s.parentID?.hex
        error = s.outcome != .ok
        var a: [String: Value] = ["mtr.outcome": .string(s.outcome.rawValue)]
        for (k, v) in s.attributes { a[k.rawValue] = Value(v) }
        if let code = s.error {
            a["mtr.error.code"] = .string(code.rawValue)
            a["mtr.error.number"] = .int(code.number)
        }
        attributes = a
    }

    init(event r: TelemetryRecord) {
        kind = .log
        name = r.event.rawValue
        start = Self.nanos(r.time)
        end = start
        error = false
        var a: [String: Value] = [:]
        for (k, v) in r.attributes { a[k.rawValue] = Value(v) }
        attributes = a
    }
}

extension ExportItem.Value {
    init(_ v: TelemetryValue) {
        switch v {
        case .int(let i): self = .int(i)
        case .double(let d): self = .double(d)
        case .bool(let b): self = .bool(b)
        case .token(let t): self = .string(t.rawValue)
        case .version(let ver): self = .string(ver.description)
        case .frames(let f): self = .strings(f.map { "\($0.image.uuidString)+0x\(String($0.offset, radix: 16))" })
        }
    }
}

/// The OTLP/HTTP JSON bodies (proto3 JSON mapping): `ExportTraceServiceRequest` and
/// `ExportLogsServiceRequest`. IDs in hex, int64 values as strings.
enum OTLP {
    struct AnyValue: Encodable {
        var stringValue: String?
        var intValue: String?
        var doubleValue: Double?
        var boolValue: Bool?
        var arrayValue: ArrayValue?
        struct ArrayValue: Encodable { var values: [AnyValue] }

        init(_ v: ExportItem.Value) {
            switch v {
            case .int(let i): intValue = String(i)
            case .double(let d): doubleValue = d
            case .bool(let b): boolValue = b
            case .string(let s): stringValue = s
            case .strings(let a): arrayValue = ArrayValue(values: a.map { AnyValue(.string($0)) })
            }
        }
    }

    struct KeyValue: Encodable {
        var key: String
        var value: AnyValue
    }

    struct Resource: Encodable { var attributes: [KeyValue] }
    struct Scope: Encodable { var name: String; var version: String }

    struct Span: Encodable {
        var traceId: String
        var spanId: String
        var parentSpanId: String?
        var name: String
        var kind = 1 // SPAN_KIND_INTERNAL
        var startTimeUnixNano: String
        var endTimeUnixNano: String
        var attributes: [KeyValue]
        var status: Status
        struct Status: Encodable { var code: Int } // 1 OK, 2 ERROR
    }
    struct ScopeSpans: Encodable { var scope: Scope; var spans: [Span] }
    struct ResourceSpans: Encodable { var resource: Resource; var scopeSpans: [ScopeSpans] }
    struct TraceRequest: Encodable { var resourceSpans: [ResourceSpans] }

    struct LogRecord: Encodable {
        var timeUnixNano: String
        var observedTimeUnixNano: String
        var severityNumber = 9 // INFO
        var eventName: String
        var attributes: [KeyValue]
    }
    struct ScopeLogs: Encodable { var scope: Scope; var logRecords: [LogRecord] }
    struct ResourceLogs: Encodable { var resource: Resource; var scopeLogs: [ScopeLogs] }
    struct LogsRequest: Encodable { var resourceLogs: [ResourceLogs] }

    static func keyValues(_ attrs: [String: ExportItem.Value]) -> [KeyValue] {
        attrs.keys.sorted().map { KeyValue(key: $0, value: AnyValue(attrs[$0]!)) }
    }

    static func resource(_ attrs: [(key: String, value: String)]) -> Resource {
        Resource(attributes: attrs.map { KeyValue(key: $0.key, value: AnyValue(.string($0.value))) })
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()

    static func traces(_ items: [ExportItem], resource: Resource, scope: Scope) throws -> Data {
        let spans = items.filter { $0.kind == .span }.map {
            Span(traceId: $0.traceID ?? "", spanId: $0.spanID ?? "", parentSpanId: $0.parentID, name: $0.name,
                 startTimeUnixNano: String($0.start), endTimeUnixNano: String($0.end),
                 attributes: keyValues($0.attributes), status: .init(code: $0.error ? 2 : 1))
        }
        return try encoder.encode(TraceRequest(resourceSpans: [
            ResourceSpans(resource: resource, scopeSpans: [ScopeSpans(scope: scope, spans: spans)]),
        ]))
    }

    static func logs(_ items: [ExportItem], resource: Resource, scope: Scope) throws -> Data {
        let records = items.filter { $0.kind == .log }.map {
            LogRecord(timeUnixNano: String($0.start), observedTimeUnixNano: String($0.start), eventName: $0.name,
                      attributes: [KeyValue(key: "event.name", value: AnyValue(.string($0.name)))] + keyValues($0.attributes))
        }
        return try encoder.encode(LogsRequest(resourceLogs: [
            ResourceLogs(resource: resource, scopeLogs: [ScopeLogs(scope: scope, logRecords: records)]),
        ]))
    }
}
