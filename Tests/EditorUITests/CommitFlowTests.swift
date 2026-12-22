// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
import MathCore
import MathExport
import Testing
@testable import EditorUI

/// A host whose commit waits until the test lets it finish.
@MainActor
final class GatedHost: EquationHost {
    var started = 0
    var running = 0
    var maxRunning = 0
    var gates: [CheckedContinuation<Void, Never>] = []
    var returnTitle: String { "Close and Return to Test" }
    let copyPasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    func load() -> Equation? { nil }
    func commit(_ pdf: EquationPDF) async throws {
        started += 1
        running += 1
        maxRunning = max(maxRunning, running)
        await withCheckedContinuation { gates.append($0) }
        running -= 1
    }
    func releaseAll() { let g = gates; gates = []; g.forEach { $0.resume() } }
}

/// Makes editor windows: offscreen, and none may stay visible (#86).
@Suite(.noVisibleWindows) struct CommitFlowTests {}

extension CommitFlowTests {

/// #74: close while File > Update is still committing. The close commit must wait for the
/// Update one (it used to run alongside it: two pastes, two clipboard snapshots).
@MainActor
@Test func closeDuringUpdateDoesNotStartASecondConcurrentCommit() async {
    let host = GatedHost()
    defer { host.copyPasteboard.releaseGlobally() }
    let c = EditorWindowController(host: host)
    c.showWindow(nil)
    c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.updateHost(nil)
    let update = c.commitTask
    await Task.yield(); await Task.yield()
    #expect(host.started == 1)
    c.window?.performClose(nil)
    await Task.yield(); await Task.yield()
    #expect(host.maxRunning == 1, "two commits ran at the same time")
    host.releaseAll()
    await update?.value
    await Task.yield(); await Task.yield()
    host.releaseAll()
    await c.commitTask?.value
}

@MainActor
final class FailingHost: EquationHost {
    struct Failure: Error {}
    var returnTitle: String { "Close and Return to Test" }
    let copyPasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    func load() -> Equation? { nil }
    func commit(_ pdf: EquationPDF) async throws { throw Failure() }
}

/// #75: Close and Return whose commit fails (Pages not frontmost, no Accessibility, Pages quit):
/// the window is gone and the equation with it. Like #64 for the native insert, the editor
/// should come back with the equation.
@MainActor
@Test func failedCloseCommitKeepsTheEditorOpen() async {
    let host = FailingHost()
    defer { host.copyPasteboard.releaseGlobally() }
    let c = EditorWindowController(host: host)
    var errors = 0
    c.onCommitError = { _, _ in errors += 1 }
    c.showWindow(nil)
    c.equationView.insertText("x+1", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(errors == 1)
    #expect(c.isOpen, "the editor closed although the equation never reached the document")
    #expect(NoVisibleWindows.presenter.shown.filter { $0 === c.window }.count == 2) // shown again
}

/// #74: an Update that finishes after the window closed must not bring the editor back
/// (onUpdated activates the editor again).
@MainActor
@Test func updateFinishingAfterCloseDoesNotReopenTheEditor() async {
    let host = GatedHost()
    defer { host.copyPasteboard.releaseGlobally() }
    let c = EditorWindowController(host: host)
    var updated = 0
    c.onUpdated = { _ in updated += 1 }
    c.showWindow(nil)
    c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.updateHost(nil)
    await Task.yield(); await Task.yield()
    c.window?.performClose(nil)
    host.releaseAll()
    for _ in 0..<50 where host.started < 2 { await Task.yield() }
    host.releaseAll()
    await c.commitTask?.value
    #expect(host.started == 2)
    #expect(updated == 0)
    #expect(!c.isOpen)
}

/// #99: the app shows the error from onCommitError (an alert). The commit must be over by
/// then: while `commitTask` is set, Cmd+E waits for it and File > Update is off, so an alert
/// that stays up would block both.
@MainActor
@Test func commitIsOverWhenTheErrorIsReported() async {
    let host = FailingHost()
    defer { host.copyPasteboard.releaseGlobally() }
    let c = EditorWindowController(host: host)
    var busyDuringError: [Bool] = []
    c.onCommitError = { c, _ in busyDuringError.append(c.commitTask != nil) }
    c.showWindow(nil)
    c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.updateHost(nil)
    await c.commitTask?.value
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(busyDuringError == [false, false])
}

/// #181: a key typed in the same instant as Cmd+W went before the equation or was lost: the
/// close gives Pages the front (onClose) before the commit starts holding the keys. The host
/// hears about the commit first, so it can hold the keys before Pages gets them.
@MainActor
@Test func theHostHearsOfTheCommitBeforeTheCloseGivesPagesTheFront() async {
    final class OrderHost: EquationHost {
        var log: [String] = []
        var returnTitle: String { "Close and Return to Test" }
        let copyPasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
        func load() -> Equation? { nil }
        func willCommit(closing: Bool) { log.append(closing ? "willCommit(close)" : "willCommit") }
        func commit(_ pdf: EquationPDF) async throws { log.append("commit") }
        func removeEquation() async throws { log.append("remove") }
    }
    let host = OrderHost()
    defer { host.copyPasteboard.releaseGlobally() }
    let c = EditorWindowController(host: host)
    c.onClose = { _ in host.log.append("close") }
    c.showWindow(nil)
    c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.updateHost(nil)
    await c.commitTask?.value
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(host.log == ["willCommit", "commit", "willCommit(close)", "close", "commit"])
}

/// #192: "Show the Dialog in Pages" brought Pages forward, but the editor stayed above its
/// window and the dialog stayed hidden. The editor is parked: out of the way, with its
/// equation, still open (not closed, no commit), and the next open shows it again.
@MainActor
@Test func aParkedEditorKeepsItsEquationAndComesBack() async {
    let host = GatedHost()
    defer { host.copyPasteboard.releaseGlobally() }
    let c = EditorWindowController(host: host)
    c.showWindow(nil)
    c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.park()
    #expect(c.isParked)
    #expect(c.isOpen)
    #expect(c.window?.isVisible == false)
    #expect(host.started == 0) // no commit
    #expect(!c.equationView.state.equation.root.items.isEmpty)
    c.showWindow(nil)
    #expect(!c.isParked)
    c.window?.orderOut(nil)
}

/// #308: the picture of a non-empty equation could not be made (`PDFWriter.make` threw). The
/// close read that as an empty equation and removed the old picture from Pages. Now nothing
/// is committed or removed, the keys are not held, and the editor comes back with the
/// equation and an alert.
@MainActor
@Test func closeWhoseFailedPictureKeepsTheOldOneAndTheEditor() async {
    final class Host: EquationHost {
        var events: [String] = []
        var returnTitle: String { "Close and Return to Test" }
        let copyPasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
        func load() -> Equation? { Equation(root: Slot(text: "a=b")) } // edit again
        func willCommit(closing: Bool) { events.append("hold") }
        func commit(_ pdf: EquationPDF) async throws { events.append("commit") }
        func removeEquation() async throws { events.append("remove") }
    }
    struct BuildFailure: Error {}
    let host = Host()
    defer { host.copyPasteboard.releaseGlobally() }
    let c = EditorWindowController(host: host)
    c.makePDF = { _, _ in throw BuildFailure() }
    var errors: [Error] = []
    c.onCommitError = { _, e in errors.append(e) }
    c.showWindow(nil)
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(host.events.isEmpty, "the old picture must stay in the document")
    #expect(errors.count == 1)
    #expect(c.isOpen, "the editor must come back with the equation")
    #expect(c.equationView.state.equation == Equation(root: Slot(text: "a=b")))
    #expect(NoVisibleWindows.presenter.shown.filter { $0 === c.window }.count == 2) // shown again
    c.closeWithoutCommit()
}

/// #308: File > Update with a picture that could not be made says so (not only a beep, as
/// for an empty equation), and sends nothing.
@MainActor
@Test func updateWhosePictureFailsIsReported() async {
    let host = RecordingHost()
    let c = EditorWindowController(host: host)
    c.makePDF = { _, _ in throw CocoaError(.fileWriteUnknown) }
    var errors = 0
    c.onCommitError = { _, _ in errors += 1 }
    c.showWindow(nil)
    c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.updateHost(nil)
    await c.commitTask?.value
    #expect(host.events.isEmpty)
    #expect(errors == 1)
    c.closeWithoutCommit()
}

/// #311: each commit is its own trace, also one queued behind another (#74): a close during
/// File > Update does not join the Update's trace. The host sees the flow it runs in.
@MainActor
@Test func aQueuedCommitGetsItsOwnTrace() async {
    final class Host: EquationHost {
        var traces: [TraceID?] = []
        var gate: CheckedContinuation<Void, Never>?
        var returnTitle: String { "Close and Return to Test" }
        let copyPasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
        func load() -> Equation? { nil }
        func commit(_ pdf: EquationPDF) async throws {
            traces.append(Flow.current?.traceID)
            if traces.count == 1 { await withCheckedContinuation { gate = $0 } }
        }
    }
    let host = Host()
    defer { host.copyPasteboard.releaseGlobally() }
    let sink = RecordedSpans()
    await Flow.$sinkOverride.withValue(sink) {
        let c = EditorWindowController(host: host)
        c.showWindow(nil)
        c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        c.updateHost(nil)
        while host.gate == nil { await Task.yield() }
        c.window?.performClose(nil) // queued behind the Update
        host.gate?.resume()
        await c.commitTask?.value
    }
    #expect(host.traces.count == 2)
    #expect(host.traces.allSatisfy { $0 != nil })
    #expect(host.traces[0] != host.traces[1], "the queued commit joined the Update's trace")
    let roots = sink.all.filter { $0.name == "mtr.commit" }
    #expect(roots.count == 2)
    #expect(Set(roots.map(\.traceID)) == Set(host.traces.compactMap { $0 }))
    #expect(roots.allSatisfy { $0.parentID == nil && $0.outcome == .ok })
}
}

/// Ended spans, for tests.
final class RecordedSpans: FlowSink, @unchecked Sendable {
    private let lock = NSLock()
    private var spans: [SpanRecord] = []
    func record(_ span: SpanRecord) { lock.withLock { spans.append(span) } }
    var all: [SpanRecord] { lock.withLock { spans } }
}
