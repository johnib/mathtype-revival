// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

/// A local record of the app's runs (#312): each log line at `.notice` or above and each
/// ended span, one JSON object per line, in `diagnostics.jsonl`. The unified log of an earlier
/// run cannot be read back by the app (after a crash or a quit); this file can, for Copy
/// Diagnostics (#328). It never leaves the Mac by itself.
///
/// Only closed fields: the message text (the one `LogPrivacyTests` checks at each `Diag.log`
/// call), category, level, span and step names, IDs, times, outcomes and codes.
///
/// At `maxBytes` the file moves to `diagnostics.1.jsonl` (the one before is dropped): at most
/// two files. Writes run on a queue of their own, never on the main thread, each line with
/// one write: a line written survives a `kill -9` (the kernel has it).
public final class DiagnosticsFile: @unchecked Sendable {
    public let folder: URL
    public var url: URL { folder.appending(path: "diagnostics.jsonl") }
    public var previousURL: URL { folder.appending(path: "diagnostics.1.jsonl") }
    let maxBytes: Int
    private let queue = DispatchQueue(label: "diagnostics.file", qos: .utility)
    // On `queue` only.
    private var handle: FileHandle?
    private var size = 0
    private let time: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()
    /// Sees whether each write ran on the main thread (tests).
    var onWrite: (@Sendable (_ onMain: Bool) -> Void)?

    public init(folder: URL, maxBytes: Int = 1_000_000) {
        self.folder = folder
        self.maxBytes = maxBytes
    }

    /// ~/Library/Logs/<app name>.
    public static func logsFolder(appName: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/\(appName)")
    }

    /// The JSON line's fields: this closed set and nothing else.
    struct Entry: Codable, Equatable {
        var t: String
        var kind: String
        var cat: String?
        var level: String?
        var msg: String?
        var span: String?
        var trace: String?
        var id: String?
        var parent: String?
        var ms: Int?
        var outcome: String?
        var error: String?
    }

    func record(_ category: Diag.Category, _ level: Diag.Level, _ line: String) {
        let now = Date()
        queue.async { [self] in
            write(Entry(t: time.string(from: now), kind: "log", cat: category.rawValue, level: level.rawValue, msg: line))
        }
    }

    func record(_ s: SpanRecord) {
        let end = Date()
        queue.async { [self] in
            write(Entry(t: time.string(from: end), kind: "span", span: s.name, trace: s.traceID.hex, id: s.spanID.hex,
                        parent: s.parentID?.hex, ms: Int(s.duration / .milliseconds(1)), outcome: s.outcome.rawValue,
                        error: s.error?.rawValue))
        }
    }

    /// Waits until the lines recorded so far are written.
    public func flush() { queue.sync {} }

    private func write(_ entry: Entry) {
        dispatchPrecondition(condition: .notOnQueue(.main))
        onWrite?(Thread.isMainThread)
        guard var data = try? encoder.encode(entry) else { return }
        data.append(0x0A)
        if handle == nil || !isInItsPlace() { open() }
        if size > 0, size + data.count > maxBytes { rotate() }
        guard let handle else { return }
        do {
            try handle.write(contentsOf: data)
            size += data.count
        } catch {
            self.handle = nil // a full disk or a removed folder: try again at the next line
        }
    }

    /// False: the user has deleted the file or its folder, or put it in the Trash. A write still works then, into a
    /// file that nobody can read (#617).
    private func isInItsPlace() -> Bool {
        var ours = stat(), there = stat()
        guard let handle, fstat(handle.fileDescriptor, &ours) == 0, stat(url.path, &there) == 0 else { return false }
        return ours.st_ino == there.st_ino && ours.st_dev == there.st_dev
    }

    private func open() {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        handle = try? FileHandle(forWritingTo: url)
        size = Int((try? handle?.seekToEnd()) ?? 0)
    }

    private func rotate() {
        try? handle?.close()
        handle = nil
        let fm = FileManager.default
        try? fm.removeItem(at: previousURL)
        try? fm.moveItem(at: url, to: previousURL)
        open()
    }
}

/// The last flows and failures, read back from `diagnostics.jsonl` and the file before it, for
/// Copy Diagnostics (#328). One short line each: time, span name, outcome, duration, and the
/// error code with its MTR reference. Only the file's closed fields go in.
public struct DiagnosticsHistory: Sendable, Equatable {
    public var flows: [String]
    public var errors: [String]

    public init(flows: [String], errors: [String]) {
        self.flows = flows
        self.errors = errors
    }

    /// Flows are the spans with no parent; errors are the spans that ended with a code.
    public static func read(_ file: DiagnosticsFile?, flowLimit: Int = 20, errorLimit: Int = 10) -> DiagnosticsHistory {
        guard let file else { return DiagnosticsHistory(flows: [], errors: []) }
        file.flush()
        let decoder = JSONDecoder()
        var spans: [DiagnosticsFile.Entry] = []
        for url in [file.previousURL, file.url] {
            guard let data = try? Data(contentsOf: url) else { continue }
            for line in data.split(separator: 0x0A) {
                guard let e = try? decoder.decode(DiagnosticsFile.Entry.self, from: Data(line)),
                      e.kind == "span", e.span != nil else { continue }
                spans.append(e)
            }
        }
        func text(_ e: DiagnosticsFile.Entry) -> String {
            var s = "\(e.t) \(e.span ?? "?") \(e.outcome ?? "?")"
            if let ms = e.ms { s += " \(ms) ms" }
            if let error = e.error {
                s += " " + (DiagCode(rawValue: error).map { "\($0.reference) (\(error))" } ?? error)
            }
            return s
        }
        return DiagnosticsHistory(
            flows: spans.filter { $0.parent == nil }.suffix(flowLimit).map(text),
            errors: spans.filter { $0.error != nil }.suffix(errorLimit).map(text))
    }
}
