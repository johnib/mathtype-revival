// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
import MathCore
import MathExport

/// A fresh directory with eq.json (x/2) for one test.
private func workspace() throws -> (dir: URL, json: URL, equation: Equation) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mtr-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let equation = Equation(root: Slot(items: [.template(Template(.fraction, [Slot(text: "x"), Slot(text: "2")]))]))
    let json = dir.appendingPathComponent("eq.json")
    try EquationCodec.encode(equation).write(to: json)
    return (dir, json, equation)
}

@Test func renderWritesAPDFWithThePayloadThatDumpReads() throws {
    let w = try workspace()
    defer { try? FileManager.default.removeItem(at: w.dir) }
    let pdf = w.dir.appendingPathComponent("eq.pdf")
    let r = try mtr("render", w.json.path, pdf.path)
    #expect(r.status == 0)
    #expect(r.out.hasPrefix("wrote \(pdf.path) "))
    let contents = try #require(PDFReader.read(Data(contentsOf: pdf)))
    #expect(contents.equation == w.equation)

    let dump = try mtr("dump", pdf.path)
    #expect(dump.status == 0)
    #expect(dump.out.contains("\"formatVersion\""))
    #expect(dump.out.contains("source: "))
    #expect(dump.out.contains("descent: "))
}

@Test func renderWritesAPNG() throws {
    let w = try workspace()
    defer { try? FileManager.default.removeItem(at: w.dir) }
    let png = w.dir.appendingPathComponent("eq.png")
    let r = try mtr("render", w.json.path, png.path)
    #expect(r.status == 0)
    #expect(try Data(contentsOf: png).starts(with: [0x89, 0x50, 0x4E, 0x47]))
}

@Test func latexAndMathMLReadJSONAndOurPDF() throws {
    let w = try workspace()
    defer { try? FileManager.default.removeItem(at: w.dir) }
    let pdf = w.dir.appendingPathComponent("eq.pdf")
    #expect(try mtr("render", w.json.path, pdf.path).status == 0)
    for input in [w.json.path, pdf.path] {
        #expect(try mtr("latex", input).out == LaTeXWriter.latex(w.equation) + "\n")
        #expect(try mtr("mathml", input).out == MathMLWriter.mathML(w.equation) + "\n")
    }
}

/// Exit codes (docs/mtr.md): 0 done, 1 an input or output failed, 64 a usage error.
@Test func exitCodes() throws {
    let w = try workspace()
    defer { try? FileManager.default.removeItem(at: w.dir) }
    let missing = w.dir.appendingPathComponent("missing.json").path
    let notOurs = w.dir.appendingPathComponent("other.pdf")
    try Data("%PDF-1.4\n%%EOF\n".utf8).write(to: notOurs)

    #expect(try mtr("latex", missing).status == 1)
    #expect(try mtr("render", missing, w.dir.appendingPathComponent("o.pdf").path).status == 1)
    #expect(try mtr("dump", notOurs.path).status == 1)
    // Other lines may come first on stderr; our message is the last one.
    #expect(try mtr("dump", notOurs.path).err.hasSuffix("mtr: no MTRV1 payload in \(notOurs.path)\n"))
    #expect(try mtr("render", w.json.path, w.dir.appendingPathComponent("o.svg").path).status == 64)
    #expect(try mtr().status == 64)
    #expect(try mtr("latex").status == 64)
    #expect(try mtr("render", w.json.path).status == 64)
}

/// The man page, the completions and docs/mtr.md name every command that `mtr help` lists.
@Test func everyCommandIsDocumentedAndCompleted() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    let help = try mtr("help").out
    let commands = help.split(separator: "\n").compactMap { line -> String? in
        let words = line.split(separator: " ").map(String.init)
        guard let i = words.firstIndex(of: "mtr"), i + 1 < words.count else { return nil }
        return words[i + 1]
    }
    #expect(Set(commands) == ["render", "dump", "latex", "mathml", "--version", "help"])
    for file in ["share/man/man1/mtr.1", "share/completions/_mtr", "share/completions/mtr.bash", "docs/mtr.md"] {
        let text = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
        for command in commands {
            let name = command == "--version" ? "version" : command
            #expect(text.contains(name), "\(file) does not name \(command)")
        }
    }
}
