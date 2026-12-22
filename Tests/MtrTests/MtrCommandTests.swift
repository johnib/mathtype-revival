// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Foundation
import ImageIO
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
    // Only the JSON on standard output, so it can go into a file and into `render` again (#516).
    #expect(try EquationCodec.decode(Data(dump.out.utf8)) == w.equation)
    #expect(dump.err.contains("source: ") && dump.err.contains("size: ") && dump.err.contains("descent: "))
    let again = w.dir.appendingPathComponent("again.json"), second = w.dir.appendingPathComponent("second.pdf")
    try Data(dump.out.utf8).write(to: again)
    #expect(try mtr("render", again.path, second.path).status == 0)
    #expect(try PDFReader.read(Data(contentsOf: second)) == contents)
}

/// #516: `render` uses what the equation says about itself: its sizes, styles, spacing and function names.
/// The app writes them all.
@Test func renderUsesTheTablesOfTheEquation() throws {
    let w = try workspace()
    defer { try? FileManager.default.removeItem(at: w.dir) }
    func size(_ change: (inout Equation) -> Void) throws -> CGSize {
        var e = w.equation
        e.root.items += Slot(text: "+erfx").items
        change(&e)
        let json = w.dir.appendingPathComponent("\(UUID().uuidString).json"), pdf = json.appendingPathExtension("pdf")
        try EquationCodec.encode(e).write(to: json)
        #expect(try mtr("render", json.path, pdf.path).status == 0)
        let png = json.appendingPathExtension("png")
        #expect(try mtr("render", json.path, png.path).status == 0)
        let size = try #require(PDFReader.read(Data(contentsOf: pdf))).size
        // The PNG is the same picture at 4x.
        let source = try #require(CGImageSourceCreateWithURL(png as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(abs(Double(image.width) - size.width * 4) <= 4, "\(image.width) and \(size.width)")
        return size
    }
    let plain = try size { _ in }
    let large = try size { $0.sizes = SizeDefinition(full: 36, percent: ["sub": 58], increment: 1) }
    #expect(large.height > plain.height * 2.5 && large.width > plain.width * 2.5, "\(plain) \(large)")
    let courier = try size { $0.styles = ["variable": StyleDefinition("Courier")] }
    #expect(courier.width > plain.width, "the font of the style")
    let bar = try size { $0.spacing = ["fractionBarOverhang": 80] }
    #expect(bar.width > plain.width + 5, "the spacing")
    let names = try size { $0.functions = ["erf"] }
    #expect(names.width != plain.width, "erf as a function name is not in italics")
}

@Test func latexAndMathMLUseTheFunctionNamesOfTheEquation() throws {
    let w = try workspace()
    defer { try? FileManager.default.removeItem(at: w.dir) }
    var e = Equation(root: Slot(text: "erfx"))
    e.functions = ["erf"]
    try EquationCodec.encode(e).write(to: w.json)
    #expect(try mtr("latex", w.json.path).out == "\\mathrm{erf}x\n")
    #expect(try mtr("mathml", w.json.path).out.contains("<mi>erf</mi>"))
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

/// Runs `command` in bash, with `mtr` as a command in it and `$1`... as the arguments.
private func bash(_ command: String, _ arguments: String...) throws -> (status: Int32, out: String, err: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = ["-c", "mtr() { \"$0\" \"$@\"; }; " + command, mtrPath.path] + arguments
    let out = Pipe(), err = Pipe()
    process.standardOutput = out
    process.standardError = err
    try process.run()
    let outData = out.fileHandleForReading.readDataToEndOfFile(), errData = err.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self))
}

/// #551: each command reads a real pipe: by the name of the standard input, as `-`, and from a process substitution.
@Test(arguments: ["cat \"$1\" | mtr COMMAND /dev/stdin OUTPUT", "cat \"$1\" | mtr COMMAND - OUTPUT", "mtr COMMAND <(cat \"$1\") OUTPUT",
                  "mtr COMMAND - OUTPUT < \"$1\""])
func eachCommandReadsAPipe(_ template: String) throws {
    func line(_ command: String, _ output: String = "") -> String {
        template.replacingOccurrences(of: "COMMAND", with: command).replacingOccurrences(of: "OUTPUT", with: output)
    }
    let w = try workspace()
    defer { try? FileManager.default.removeItem(at: w.dir) }
    // More than a pipe holds at one time (64 KB).
    let json = try EquationCodec.encode(w.equation) + Data(repeating: 0x20, count: 300_000)
    try json.write(to: w.json)
    let pdf = w.dir.appendingPathComponent("eq.pdf")
    let render = try bash(line("render", "\"$2\""), w.json.path, pdf.path)
    #expect(render.status == 0 && render.out.hasPrefix("wrote \(pdf.path) "), "\(render.err)")
    #expect(try PDFReader.read(Data(contentsOf: pdf))?.equation == w.equation)
    for input in [w.json.path, pdf.path] {
        #expect(try bash(line("latex"), input).out == LaTeXWriter.latex(w.equation) + "\n")
        #expect(try bash(line("mathml"), input).out == MathMLWriter.mathML(w.equation) + "\n")
    }
    #expect(try EquationCodec.decode(Data(bash(line("dump"), pdf.path).out.utf8)) == w.equation)
}

@Test func anInputThatCannotBeReadIsNamed() throws {
    let w = try workspace()
    defer { try? FileManager.default.removeItem(at: w.dir) }
    for path in [w.dir.path, w.dir.appendingPathComponent("missing").path] {
        for r in [try mtr("latex", path), try mtr("dump", path), try mtr("render", path, w.dir.appendingPathComponent("o.pdf").path)] {
            #expect(r.status == 1 && r.err.hasSuffix("mtr: cannot read \(path)\n"), "\(r.err)")
        }
    }
    // Nothing in the pipe, and no standard input at all.
    #expect(try bash("printf '' | mtr latex -").status == 1)
    #expect(try bash("mtr latex - <&-").err.hasSuffix("mtr: cannot read -\n"))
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
    // A wrong number of arguments, also for the options (#516).
    for arguments in [["--version", "x"], ["-h", "x"], ["--help", "x", "y"], ["help", "x"], ["help", "latex", "x"], ["latex", "-h", "x"]] {
        let r = arguments.count == 2 ? try mtr(arguments[0], arguments[1]) : try mtr(arguments[0], arguments[1], arguments[2])
        #expect(r.status == 64 && r.out.isEmpty && r.err.contains("usage: mtr render"), "\(arguments)")
    }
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
