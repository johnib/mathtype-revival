// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import Diagnostics

// #328: Copy Diagnostics reads the last flows and errors back from diagnostics.jsonl (#312).

private func tempFolder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "mtr-hist-\(UUID().uuidString)")
}

/// The last 20 flows (top-level spans) and the last 10 failures with their MTR references,
/// oldest first, across the rotated file too.
@Test func theHistoryHasTheLastFlowsAndErrors() throws {
    let folder = tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = DiagnosticsFile(folder: folder, maxBytes: 12_000)
    Diag.$fileOverride.withValue(file) {
        for i in 0..<30 {
            let flow = Flow.begin(.commit)
            if i % 2 == 0 {
                flow.child(.baselineShift).end(outcome: .insertedNotFinished, error: .axTimeout)
                flow.end(outcome: .insertedNotFinished, error: .insertedButNotFinished)
            } else {
                flow.end()
            }
        }
    }
    file.flush()
    #expect(FileManager.default.fileExists(atPath: file.previousURL.path), "the history spans both files")
    let h = DiagnosticsHistory.read(file)
    #expect(h.flows.count == 20)
    #expect(h.flows.allSatisfy { $0.contains("commit") })
    #expect(h.flows.last?.contains("ok") == true)
    #expect(h.flows.contains { $0.contains("inserted_not_finished") && $0.contains("MTR-403") })
    #expect(h.errors.count == 10)
    #expect(h.errors.contains { $0.contains("MTR-502") && $0.contains("ax_timeout") })
    #expect(h.errors.contains { $0.contains("MTR-403") })
}

@Test func noFileMeansNoHistory() {
    #expect(DiagnosticsHistory.read(nil) == DiagnosticsHistory(flows: [], errors: []))
    let h = DiagnosticsHistory.read(DiagnosticsFile(folder: tempFolder()))
    #expect(h.flows.isEmpty && h.errors.isEmpty)
}

/// A damaged line (a crash mid-write is not possible, but a user can edit the file) is skipped.
@Test func damagedLinesAreSkipped() throws {
    let folder = tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = DiagnosticsFile(folder: folder)
    let good = #"{"kind":"span","span":"mtr.commit","ms":12,"outcome":"ok","t":"2026-12-21T10:00:00.000Z","id":"a"}"#
    try Data("not json\n\(good)\n{\"kind\":\n".utf8).write(to: file.url)
    let h = DiagnosticsHistory.read(file)
    #expect(h.flows == ["2026-12-21T10:00:00.000Z mtr.commit ok 12 ms"])
}

/// Two full files (2 MB) read quickly: Copy Diagnostics has 2 s, and the read takes a small part
/// of that. The limit is far above it, for a slow machine that runs other tests too.
@Test func readingTwoFullFilesIsQuick() {
    let folder = tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = DiagnosticsFile(folder: folder)
    Diag.$fileOverride.withValue(file) {
        for i in 0..<20_000 {
            Diag.log(.commit, .notice, "commit times (ms): total \(i)")
            Flow.begin(.commit).end()
        }
    }
    file.flush()
    let start = ContinuousClock.now
    let h = DiagnosticsHistory.read(file)
    #expect(ContinuousClock.now - start < .seconds(10))
    #expect(h.flows.count == 20)
}
