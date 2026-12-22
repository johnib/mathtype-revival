// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import EditorUI
import MathCore
import MathExport
import Testing
@testable import PagesBridge

/// A pasteboard in this process. Each call to a real one goes to the pasteboard server and back; a test that
/// makes hundreds of commits then holds the main thread for half a minute, most of it for these calls (#522).
///
/// Only for the tests with many commits (`.manyCommits`). The others have real pasteboards, and
/// `aPasteboardInMemoryIsLikeARealOne` compares the two. It holds one item, as all copies in those tests.
final class MemoryPasteboard: SteppedPasteboard {
    /// The pasteboard for a test: in memory in a test with `.manyCommits`, else a real one with its own name.
    @MainActor static func make() -> NSPasteboard {
        let pb = NSPasteboard(name: .init("mtr-test-\(UUID().uuidString)"))
        if isUsed {
            object_setClass(pb, MemoryPasteboard.self)
            objc_setAssociatedObject(pb, &key, Store(), .OBJC_ASSOCIATION_RETAIN)
        }
        return pb
    }
    @TaskLocal fileprivate static var isUsed = false

    // No stored property, and no init: the class is set on an object that is there already.
    private final class Store {
        /// nil data: the type is there and has no data yet.
        var content: [(type: PasteboardType, data: Data?)] = []
        var count = 1
    }
    private nonisolated(unsafe) static var key = 0
    private var store: Store { objc_getAssociatedObject(self, &Self.key) as! Store }

    override var changeCount: Int { store.count }

    override func clearContents() -> Int {
        store.content = []
        store.count += 1
        return store.count
    }
    override func prepareForNewContents(with options: ContentsOptions = []) -> Int { clearContents() }
    override func declareTypes(_ types: [PasteboardType], owner: Any?) -> Int {
        clearContents()
        return addTypes(types, owner: owner)
    }

    override func storedTypes() -> [PasteboardType]? { store.content.map(\.type) }
    override func addTypes(_ types: [PasteboardType], owner: Any?) -> Int {
        for t in types where !store.content.contains(where: { $0.type == t }) { store.content.append((t, nil)) }
        return store.count
    }

    override func setData(_ data: Data?, forType type: PasteboardType) -> Bool {
        addTypes([type], owner: nil)
        store.content[store.content.firstIndex { $0.type == type }!].data = data
        return true
    }
    override func setString(_ string: String, forType type: PasteboardType) -> Bool { setData(Data(string.utf8), forType: type) }
    override func data(forType type: PasteboardType) -> Data? { store.content.first { $0.type == type }?.data }
    override func string(forType type: PasteboardType) -> String? { data(forType: type).map { String(decoding: $0, as: UTF8.self) } }

    override var pasteboardItems: [NSPasteboardItem]? {
        if store.content.isEmpty { return [] }
        let item = NSPasteboardItem()
        for case let (type, data?) in store.content { item.setData(data, forType: type) }
        return [item]
    }
    override func writeObjects(_ objects: [any NSPasteboardWriting]) -> Bool { preconditionFailure("one item only") }
}

/// For a test that makes many commits: pasteboards in memory.
struct ManyCommits: TestTrait, TestScoping {
    func provideScope(for test: Test, testCase: Test.Case?,
                      performing function: @Sendable () async throws -> Void) async throws {
        try await MemoryPasteboard.$isUsed.withValue(true) { try await function() }
    }
}

extension Trait where Self == ManyCommits {
    static var manyCommits: Self { ManyCommits() }
}

/// What the commit, the fake Pages and another program do with a pasteboard gives the same in memory.
@MainActor
@Test(.manyCommits) func aPasteboardInMemoryIsLikeARealOne() throws {
    let real = NSPasteboard(name: .init("mtr-test-\(UUID().uuidString)")), memory = MemoryPasteboard.make()
    defer { real.releaseGlobally() }
    #expect(memory is MemoryPasteboard && ClipboardLoan.on(memory) !== ClipboardLoan.on(MemoryPasteboard.make()))
    let pdf = try PDFWriter.make(Equation(root: Slot(text: "x")))
    let steps: [(String, @MainActor (NSPasteboard) -> Void)] = [
        ("a copy by the user", { $0.clearContents(); $0.setString("OLD \u{5D0}", forType: .string) }),
        ("the equation", { EquationClipboard.write(pdf, to: $0, temporary: true) }),
        ("text in Pages", { pagesCopy(rich: "a\u{FFFC}\u{200B}", plain: "a", pdf: pdf.data, to: $0, atOnce: true) }),
        ("a picture in Pages", { pagesObjectCopy(pdf.data, to: $0); SteppedPasteboard.finish($0) }),
        ("a new type", { $0.addTypes([.init("com.example.manager")], owner: nil) }),
        ("put back", { PasteboardSnapshot($0).restore(to: $0) }),
        ("declared", { $0.declareTypes([.string], owner: nil); $0.setString("new", forType: .string) }),
        ("a clear", { $0.clearContents() }),
    ]
    /// The real pasteboard adds the old names of some types.
    func types(_ t: [NSPasteboard.PasteboardType]?) -> [String] { (t ?? []).map(\.rawValue).filter { $0.contains(".") && !$0.hasPrefix("dyn.") } }
    /// An RTFD has the time of its files in it, in seconds, so two of the same text can be different (seen in CI).
    func content(_ data: Data?, _ type: String) -> [Data]? {
        guard type == NSPasteboard.PasteboardType.rtfd.rawValue, let data,
              let files = FileWrapper(serializedRepresentation: data)?.fileWrappers else { return data.map { [$0] } }
        return files.sorted { $0.key < $1.key }.flatMap { [Data($0.key.utf8), $0.value.regularFileContents ?? Data()] }
    }
    for (name, step) in steps {
        let before = (real.changeCount, memory.changeCount)
        step(real)
        step(memory)
        #expect(real.changeCount - before.0 == memory.changeCount - before.1, "\(name)")
        #expect(types(real.types) == types(memory.types), "\(name)")
        for t in types(real.types).map(NSPasteboard.PasteboardType.init(rawValue:)) {
            #expect(content(real.data(forType: t), t.rawValue) == content(memory.data(forType: t), t.rawValue), "\(name): \(t.rawValue)")
        }
        #expect(real.string(forType: .string) == memory.string(forType: .string), "\(name)")
        // A type with no data is not in the item in memory; the app keeps no such type.
        let items = [real, memory].map { pb in
            (pb.pasteboardItems ?? []).map { item in types(item.types).compactMap { t in content(item.data(forType: .init(t)), t).map { "\(t) \($0.hashValue)" } } }
        }
        #expect(items[0] == items[1], "\(name)")
        #expect(PagesSelection.isFromPages(real) == PagesSelection.isFromPages(memory), "\(name)")
        #expect(PagesSelection.equationPDF(on: real)?.data == PagesSelection.equationPDF(on: memory)?.data, "\(name)")
    }
}
