// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import Diagnostics
@testable import PagesBridge

private func tempFolder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "mtr-diag-\(UUID().uuidString)")
}

private func lines(of url: URL) throws -> [[String: Any]] {
    try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map {
        try #require(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])
    }
}

/// #312: 100,000 lines keep the folder at 2 MB or less: two files of at most 1 MB.
@Test func theFileIsCappedAtTwoFilesOfOneMegabyte() throws {
    let folder = tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = DiagnosticsFile(folder: folder)
    for i in 0..<100_000 { file.record(.commit, .notice, "commit times (ms): front \(i), total \(i)") }
    file.flush()
    let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    #expect(names == ["diagnostics.1.jsonl", "diagnostics.jsonl"])
    let sizes = try names.map {
        try #require(FileManager.default.attributesOfItem(atPath: folder.appending(path: $0).path)[.size] as? Int)
    }
    #expect(sizes.allSatisfy { $0 <= 1_000_000 })
    #expect(sizes.reduce(0, +) <= 2_000_000)
    // The newest line is the last one written.
    let last = try #require(try lines(of: file.url).last)
    #expect(last["msg"] as? String == "commit times (ms): front 99999, total 99999")
}

/// #617: the user deletes the folder, or only the file, or puts the folder in the Trash (a move), while the app runs.
@Test(arguments: ["folder deleted", "file deleted", "folder moved"])
func theFileComesBackAfterItWasDeleted(_ what: String) throws {
    let folder = tempFolder(), trash = tempFolder()
    defer { for f in [folder, trash] { try? FileManager.default.removeItem(at: f) } }
    let file = DiagnosticsFile(folder: folder)
    file.record(.app, .notice, "one")
    file.flush()
    switch what {
    case "folder deleted": try FileManager.default.removeItem(at: folder)
    case "file deleted": try FileManager.default.removeItem(at: file.url)
    default: try FileManager.default.moveItem(at: folder, to: trash)
    }
    file.record(.app, .notice, "two")
    file.record(.app, .notice, "three")
    file.flush()
    #expect(try lines(of: file.url).map { $0["msg"] as? String } == ["two", "three"])
}

/// No file write runs on the main thread, also for lines logged from it.
@MainActor
@Test func noFileWriteRunsOnTheMainThread() {
    let folder = tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = DiagnosticsFile(folder: folder)
    let onMain = Flags()
    file.onWrite = { onMain.append($0) }
    #expect(Thread.isMainThread)
    Diag.$fileOverride.withValue(file) {
        Diag.log(.commit, .notice, "commit times (ms): total 1")
        Flow.begin(.commit).end()
    }
    file.flush()
    #expect(onMain.all.count == 4) // the line, the flow's begin and end lines, the span
    #expect(!onMain.all.contains(true))
}

/// The starts and ends of flows and the failures are kept; steps and keys are not. A span
/// is its names, IDs, time, outcome and code: the closed fields only.
@Test func theFileKeepsNoticesAndSpansWithClosedFields() throws {
    let folder = tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = DiagnosticsFile(folder: folder)
    var trace: TraceID?
    Diag.$fileOverride.withValue(file) {
        Diag.log(.keyhold, .debug, "a key")
        Diag.log(.commit, .info, "a step")
        Diag.log(.commit, .error, "Pages did not answer Cmd+C: nothing changed")
        let flow = Flow.begin(.remove)
        trace = flow.traceID
        flow.end(error: PagesBridgeError.noCopyAnswer)
    }
    file.flush()
    let all = try lines(of: file.url)
    let msgs = all.compactMap { $0["msg"] as? String }
    #expect(!msgs.contains("a key") && !msgs.contains("a step"))
    #expect(msgs.contains("Pages did not answer Cmd+C: nothing changed"))
    let span = try #require(all.first { $0["kind"] as? String == "span" })
    #expect(span["span"] as? String == "mtr.remove")
    #expect(span["trace"] as? String == trace?.hex)
    #expect(span["outcome"] as? String == "nothing_inserted")
    #expect(span["error"] as? String == "no_copy_answer")
    let closed: Set<String> = ["t", "kind", "cat", "level", "msg", "span", "trace", "id", "parent", "ms", "outcome", "error"]
    #expect(all.allSatisfy { Set($0.keys).isSubset(of: closed) })
}

/// A line is on disk as soon as it is written, with no buffer of ours: a `kill -9` after
/// that loses nothing. Read back by another handle without closing the writer.
@Test func theLastFlowIsOnDiskWithoutAClose() throws {
    let folder = tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = DiagnosticsFile(folder: folder)
    Diag.$fileOverride.withValue(file) { Flow.begin(.commit).end() }
    file.flush()
    // The span, then its "flow end" line.
    let last = try lines(of: file.url).suffix(2)
    #expect(last.first?["span"] as? String == "mtr.commit")
    #expect(last.last?["msg"] as? String == "flow end span=mtr.commit outcome=ok trace=\(last.first?["trace"] as? String ?? "?")".replacingOccurrences(of: #"trace=(\w{8})\w*"#, with: "trace=$1", options: .regularExpression))
}

private final class Flags: @unchecked Sendable {
    private let lock = NSLock()
    private var flags: [Bool] = []
    func append(_ b: Bool) { lock.withLock { flags.append(b) } }
    var all: [Bool] { lock.withLock { flags } }
}
