// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import Diagnostics
@testable import PagesBridge

/// Ended spans, for tests.
final class SpanLog: FlowSink, @unchecked Sendable {
    private let lock = NSLock()
    private var spans: [SpanRecord] = []
    func record(_ span: SpanRecord) { lock.withLock { spans.append(span) } }
    var all: [SpanRecord] { lock.withLock { spans } }
}

/// The edit-again read runs in the open's flow, although its task starts later.
@MainActor
@Test func theEditAgainReadRunsInTheOpensFlow() async {
    let gate = EditAgainGate()
    let open = Flow.begin(.open)
    var seen: TraceID?
    gate.start(in: open) { seen = Flow.current?.traceID }
    await gate.task?.value
    #expect(seen == open.traceID)
    open.end()
}

@Test func spansNestStepAndEndOnce() {
    let sink = SpanLog()
    Flow.$sinkOverride.withValue(sink) {
        let root = Flow.begin(.open)
        let child = root.child(.documentName)
        child.end()
        root.step(.front)
        root.step(.select) // ends front
        root.end(error: PagesBridgeError.keysNotHandled) // ends select
        root.end() // a second end does nothing
        #expect(root.traceID.hex.count == 32 && root.spanID.hex.count == 16)
        #expect(child.traceID == root.traceID && child.parentID == root.spanID)
    }
    #expect(sink.all.map(\.name) == ["mtr.document_name", "front", "select", "mtr.open"])
    let open = sink.all.last
    #expect(open?.outcome == .nothingInserted && open?.error == .keysNotHandled)
    #expect(sink.all.filter { $0.name == "mtr.open" }.count == 1)
}

/// Two flows never share a trace ID.
@Test func everyFlowHasANewTrace() {
    let ids = (0..<100).map { _ in Flow.begin(.commit) }
    #expect(Set(ids.map(\.traceID)).count == 100)
    ids.forEach { $0.end() }
}
