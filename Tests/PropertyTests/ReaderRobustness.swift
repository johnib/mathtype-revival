import CoreGraphics
import Foundation
import Testing
import MathCore
import MathExport

/// Property 6: the readers (PDFReader, Payload, EquationCodec) take any bytes from the
/// pasteboard without crashing or hanging. Each case has a time limit.
enum Reader {
    static let timeLimit: Duration = .seconds(2)

    /// Runs every reader on `data` and returns a problem, if any (a crash ends the process).
    static func problem(_ data: Data) -> String? {
        let clock = ContinuousClock()
        let start = clock.now
        _ = PDFReader.read(data)
        _ = try? EquationCodec.decode(data)
        let text = String(decoding: data, as: UTF8.self)
        _ = Payload.decode(text)
        _ = Payload.decode(Payload.prefix + text)
        let took = clock.now - start
        return took > timeLimit ? "readers took \(took) for \(data.count) bytes" : nil
    }

    /// A PDF with `payload` in the Info dict Keywords (as the writer puts it).
    static func pdf(payload: String) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 10, height: 10)
        let info: [CFString: Any] = [kCGPDFContextKeywords: payload]
        let ctx = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, info as CFDictionary)!
        ctx.beginPDFPage(nil); ctx.endPDFPage(); ctx.closePDF()
        return data as Data
    }

    /// JSON of an equation nested `depth` templates deep (a square root in a square root ...).
    static func deepJSON(depth: Int) -> String {
        let open = #"{"template":{"kind":"squareRoot","slots":[{"size":"full","items":["#
        let close = "]}]}}"
        return #"{"formatVersion":4,"root":{"size":"full","items":["#
            + String(repeating: open, count: depth) + String(repeating: close, count: depth) + "]}}"
    }

    /// True if a JSON payload holds a matrix whose rows x columns overflows Int (#73).
    static func hasOverflowingMatrix(_ json: String) -> Bool {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed]) else { return false }
        func walk(_ o: Any) -> Bool {
            if let d = o as? [String: Any] {
                if let r = d["rows"] as? NSNumber, let c = d["columns"] as? NSNumber,
                   r.int64Value.multipliedReportingOverflow(by: c.int64Value).overflow
                    || r.doubleValue * c.doubleValue > Double(Int.max) { return true }
                return d.values.contains(where: walk)
            }
            if let a = o as? [Any] { return a.contains(where: walk) }
            return false
        }
        return walk(obj)
    }
}

@Test(arguments: Seeds.chunks)
func readersSurviveRandomBytes(chunk: Int) {
    for seed in Seeds.chunk(chunk, of: Seeds.chunks.count) {
        var rng = SeededRNG(seed: seed)
        let n = rng.int(0...4096)
        var bytes = (0..<n).map { _ in UInt8.random(in: 0...255, using: &rng) }
        // Half the cases look like a PDF or a payload at the start.
        if rng.chance(0.25) { bytes = Array("%PDF-1.3\n".utf8) + bytes }
        if rng.chance(0.25) { bytes = Array("MTRV1:{\"formatVersion\":4,".utf8) + bytes }
        if let p = Reader.problem(Data(bytes)) { Issue.record("seed \(seed): \(p)") }
    }
}

/// Real exported PDFs, truncated and with random bytes changed.
@Suite(.serialized) struct DamagedPDFs {
    @Test(arguments: Seeds.chunks)
    func truncatedAndCorruptedPDFs(chunk: Int) throws {
        #expect(FontWarmup.done)
        var gen = EquationGenerator()
        gen.maxDepth = 3
        // One PDF per 10 seeds keeps the cost down (damaged PDFs are slow to parse);
        // each gives several damaged copies.
        for seed in Seeds.chunk(chunk, of: Seeds.chunks.count).enumerated().filter({ $0.offset % 10 == 0 }).map(\.element) {
            var rng = SeededRNG(seed: seed)
            let eq = gen.equation(&rng)
            if eq.hasInklessSpace { continue } // layout trap, see KnownIssues.whitespaceSlot
            let pdf = try PDFWriter.make(eq).data
            for _ in 0..<3 {
                let cut = pdf.prefix(rng.int(0...pdf.count))
                if let p = Reader.problem(cut) { Issue.record("seed \(seed), truncated to \(cut.count): \(p)") }
                if let back = PDFReader.read(cut), back.equation != eq {
                    Issue.record("seed \(seed): truncated PDF read as a different equation")
                }
                var bad = pdf
                for _ in 0..<rng.int(1...20) { bad[rng.int(0...(bad.count - 1))] = UInt8.random(in: 0...255, using: &rng) }
                if let p = Reader.problem(bad) { Issue.record("seed \(seed), corrupted: \(p)") }
            }
        }
    }
}

/// Valid payload JSON with random edits: deleted / inserted / swapped characters and
/// numbers replaced by edge values. Decode must throw or succeed, not crash.
@Test(arguments: Seeds.chunks)
func mutatedPayloadsDecodeOrThrow(chunk: Int) {
    var gen = EquationGenerator()
    gen.maxDepth = 3
    let edgeNumbers = ["-1", "0", "1e308", "-9223372036854775808", "9223372036854775807", "4294967296", "1.5", "\"7\"", "null"]
    var skippedOverflow = 0
    for seed in Seeds.chunk(chunk, of: Seeds.chunks.count) {
        var rng = SeededRNG(seed: seed)
        var s = Array(gen.equation(&rng).json.unicodeScalars)
        for _ in 0..<rng.int(1...6) {
            guard !s.isEmpty else { break }
            let i = rng.int(0...(s.count - 1))
            switch rng.int(0...3) {
            case 0: s.remove(at: i)
            case 1: s.insert(rng.pick(Array("{}[]:,\"\\0x".unicodeScalars)), at: i)
            case 2: s[i] = rng.pick(EquationGenerator.scalars)
            default:
                // Replace the number at or after i.
                guard let start = s[i...].firstIndex(where: { ("0"..."9").contains($0) }) else { break }
                let end = s[start...].firstIndex(where: { !("0"..."9").contains($0) }) ?? s.endIndex
                s.replaceSubrange(start..<end, with: Array(rng.pick(edgeNumbers).unicodeScalars))
            }
        }
        let json = String(String.UnicodeScalarView(s))
        if Reader.hasOverflowingMatrix(json) { skippedOverflow += 1; continue } // traps: #73
        if let p = Reader.problem(Data(json.utf8)) { Issue.record("seed \(seed): \(p)\n\(json)") }
        if let p = Reader.problem(Reader.pdf(payload: Payload.prefix + json)) { Issue.record("seed \(seed) in a PDF: \(p)") }
    }
    if skippedOverflow > 0 {
        withKnownIssue("#73: matrix rows x columns overflow traps on decode", isIntermittent: true) {
            Issue.record("\(skippedOverflow) mutated payloads with an overflowing matrix were not run")
        }
    }
}

@Test func hugeStringsDecodeOrThrow() {
    let big = String(repeating: "\u{1D538}", count: 1 << 18) // 1 MB of 𝔸
    let cases = [
        #"{"formatVersion":4,"root":{"size":"full","items":[{"char":{"ch":"\#(big)"}}]}}"#,
        #"{"formatVersion":4,"root":{"size":"full","items":[{"char":{"ch":"x","font":{"family":"\#(big)","bold":false,"italic":false}}}]}}"#,
        #"{"formatVersion":4,"root":{"size":"full","items":[{"template":{"kind":"\#(big)","slots":[]}}]}}"#,
        #"{"formatVersion":4,"\#(big)":1}"#,
        Payload.prefix + String(repeating: "[", count: 1 << 20),
    ]
    for json in cases {
        if let p = Reader.problem(Data(json.utf8)) { Issue.record(Comment(rawValue: p)) }
        if let p = Reader.problem(Reader.pdf(payload: json.hasPrefix(Payload.prefix) ? json : Payload.prefix + json)) {
            Issue.record(Comment(rawValue: "in a PDF: \(p)"))
        }
    }
}

/// 10,000 nested templates: decode must throw or succeed, not overflow the stack or hang.
/// Runs in a child process, so a crash fails this test instead of ending the run.
@Test func deeplyNestedPayloadDoesNotCrash() async {
    let took = await ContinuousClock().measure {
        await #expect(processExitsWith: .success) {
            let json = Reader.deepJSON(depth: 10_000)
            _ = try? EquationCodec.decode(Data(json.utf8))
            _ = Payload.decode(Payload.prefix + json)
            _ = PDFReader.read(Reader.pdf(payload: Payload.prefix + json))
        }
    }
    #expect(took < .seconds(10))
}
