// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import os

/// The app's log (#309): one subsystem, a category for each area, levels by what a line is.
/// The message is ours (`LogPrivacyTests` reads every call: no user content in it, #189).
/// Fields are typed: numbers, flags and our own enum tokens, never free text.
public enum Diag {
    /// From the bundle at run time, so a new bundle ID needs no change here (#229).
    public static let subsystem = Bundle.main.bundleIdentifier ?? "dev.local.mathtyperevival"

    public enum Category: String, CaseIterable, Sendable {
        case app, hotkey, open, commit, native, keyhold, ax, baseline, editor, diagnostics, telemetry
    }

    /// `.debug` each key and poll; `.info` a step in a flow; `.notice` the start or end of a
    /// flow; `.error` a failed flow; `.fault` a broken invariant.
    public enum Level: String, Sendable {
        case debug, info, notice, error, fault

        /// Written to the local file: the start and end of a flow, and failures.
        var isKept: Bool { self != .debug && self != .info }
    }

    /// Sees each line logged in its task and the tasks started from it (tests: each test
    /// sees only its own lines, while the others run in parallel).
    @TaskLocal public static var observer: (@Sendable (Category, Level, String) -> Void)?

    /// The local diagnostics file (#312): the app sets it once at launch; tests and the CLI
    /// have none.
    nonisolated(unsafe) public static var file: DiagnosticsFile?
    /// A file for the lines and spans of this task (tests).
    @TaskLocal public static var fileOverride: DiagnosticsFile?
    static var currentFile: DiagnosticsFile? { fileOverride ?? file }

    private static let loggers: [Category: Logger] = Dictionary(
        uniqueKeysWithValues: Category.allCases.map { ($0, Logger(subsystem: subsystem, category: $0.rawValue)) })

    /// A copy on stderr only for a terminal, or with the `MTRLogToStderr` default: an app
    /// opened from Finder or by Homebrew has nobody reading it.
    static let toStderr = writesToStderr(isTTY: isatty(STDERR_FILENO) != 0,
                                         asked: UserDefaults.standard.bool(forKey: "MTRLogToStderr"))

    static func writesToStderr(isTTY: Bool, asked: Bool) -> Bool { isTTY || asked }

    public static func log(_ category: Category, _ level: Level, _ message: String,
                           fields: KeyValuePairs<String, DiagValue> = [:]) {
        let line = render(message, fields: fields)
        let logger = loggers[category]!
        switch level {
        case .debug: logger.debug("\(line, privacy: .public)")
        case .info: logger.info("\(line, privacy: .public)")
        case .notice: logger.notice("\(line, privacy: .public)")
        case .error: logger.error("\(line, privacy: .public)")
        case .fault: logger.fault("\(line, privacy: .public)")
        }
        if toStderr { FileHandle.standardError.write(Data("[\(category.rawValue)] \(line)\n".utf8)) }
        recent.append("[\(category.rawValue)] \(level.rawValue) \(line)")
        if level.isKept { currentFile?.record(category, level, line) }
        observer?(category, level, line)
    }

    /// The last lines this process logged, for Help > Copy Diagnostics (#328): kept in memory,
    /// the same text as the log (no user content, `LogPrivacyTests`).
    public static let recent = RecentLines(limit: 400)

    /// "message k=v k=v".
    static func render(_ message: String, fields: KeyValuePairs<String, DiagValue>) -> String {
        fields.isEmpty ? message : message + " " + fields.map { "\($0.key)=\($0.value.text)" }.joined(separator: " ")
    }
}

/// An enum whose cases may go into a log field as their raw value: ours, so no user content.
public protocol DiagToken: RawRepresentable where RawValue == String {}

/// A log field value: a number, a flag or one of our tokens. No free text.
public struct DiagValue: Sendable, Equatable {
    let text: String
    private init(_ text: String) { self.text = text }
    public static func int(_ v: Int) -> DiagValue { DiagValue(String(v)) }
    public static func double(_ v: Double) -> DiagValue { DiagValue(String(format: "%.1f", v)) }
    public static func bool(_ v: Bool) -> DiagValue { DiagValue(v ? "true" : "false") }
    public static func token<T: DiagToken>(_ t: T) -> DiagValue { DiagValue(t.rawValue) }
    /// A trace ID's first 8 hex characters: random, never content (#311).
    public static func trace(_ id: TraceID) -> DiagValue { DiagValue(id.short) }
}

/// The front app, as the log names it: never another app's bundle ID (#309).
public enum FrontApp: String, CaseIterable, DiagToken, Sendable {
    case pages, `self`, other, none

    public static func of(bundleID: String?, pages: String,
                          me: String? = Bundle.main.bundleIdentifier) -> FrontApp {
        guard let bundleID else { return .none }
        if bundleID == pages { return .pages }
        if let me, bundleID == me { return .`self` }
        return .other
    }
}

/// A ring of the last `limit` log lines, with their time.
public final class RecentLines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    private let limit: Int
    private let formatter = ISO8601DateFormatter()

    init(limit: Int) { self.limit = limit }

    func append(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        lines.append(formatter.string(from: Date()) + " " + line)
        if lines.count > limit { lines.removeFirst(lines.count - limit) }
    }

    /// The lines, oldest first.
    public var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }
}
