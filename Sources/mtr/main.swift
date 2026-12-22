// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import MathCore
import MathExport
import MathLayout

/// Each command: its arguments and what it does. The order is the order of the usage text.
let commands: KeyValuePairs = [
    "render": ("<eq.json> <out.pdf|out.png>",
               "lays out the equation JSON and writes a PDF (with the payload) or a PNG (4x)."),
    "dump": ("<in.pdf>", "prints the payload JSON, the page size and the descent of an equation PDF."),
    "latex": ("<eq.json|eq.pdf>", "prints the equation as LaTeX (math mode, no $)."),
    "mathml": ("<eq.json|eq.pdf>", "prints the equation as presentation MathML."),
]

let usage = """
usage: \(commands.map { "mtr \($0.key) \($0.value.0)" }.joined(separator: "\n       "))
       mtr --version
       mtr help | -h | --help

\(commands.map { $0.key.padding(toLength: 8, withPad: " ", startingAt: 0) + $0.value.1 }.joined(separator: "\n"))

Add -h to a command for its usage.
"""

/// The usage of one command, for `mtr <command> -h`.
func usage(of command: String) -> String? {
    commands.first { $0.key == command }.map { "usage: mtr \($0.key) \($0.value.0)\n\n\($0.value.1)" }
}

/// An equation from a JSON file, or from the payload of one of our PDFs.
func loadEquation(_ path: String) -> Equation {
    guard let data = FileManager.default.contents(atPath: path) else { fail("cannot read \(path)") }
    if data.starts(with: Data("%PDF".utf8)) {
        guard let contents = PDFReader.read(data) else { fail("no MTRV1 payload in \(path)") }
        return contents.equation
    }
    do { return try EquationCodec.decode(data) } catch { fail("\(path): \(error)") }
}

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data(("mtr: " + message + "\n").utf8))
    exit(code)
}

let args = Array(CommandLine.arguments.dropFirst())
// Rendering needs STIX Two Math; without it, say so instead of crashing (#294).
if args.first == "render", let problem = MathFont.problem() { fail(problem) }
switch args.first {
case "help", "-h", "--help":
    print(usage)
case "--version":
    print("mtr \(ReleaseVersion.version)")
case let command? where args.count == 2 && ["-h", "--help"].contains(args[1]) && usage(of: command) != nil:
    print(usage(of: command)!)
case "render" where args.count == 3:
    let input = URL(fileURLWithPath: args[1]), output = URL(fileURLWithPath: args[2])
    do {
        let equation = try EquationCodec.decode(Data(contentsOf: input))
        switch output.pathExtension.lowercased() {
        case "pdf":
            let pdf = try PDFWriter.make(equation)
            try pdf.data.write(to: output)
            print("wrote \(output.path) \(pdf.size.width) x \(pdf.size.height) pt, descent \(pdf.descent)")
        case "png":
            try PNGWriter.make(equation).write(to: output)
            print("wrote \(output.path)")
        default:
            fail("output must end in .pdf or .png", code: 64)
        }
    } catch {
        fail("\(error)")
    }
case "dump" where args.count == 2:
    guard let data = FileManager.default.contents(atPath: args[1]) else { fail("cannot read \(args[1])") }
    guard let contents = PDFReader.read(data) else { fail("no MTRV1 payload in \(args[1])") }
    let json = (try? EquationCodec.encode(contents.equation, pretty: true)).map { String(decoding: $0, as: UTF8.self) } ?? "?"
    print(json)
    print("source: \(contents.source.rawValue)")
    print("size: \(contents.size.width) x \(contents.size.height)")
    print("descent: \(contents.descent.map { "\($0)" } ?? "none")")
case "latex" where args.count == 2:
    print(LaTeXWriter.latex(loadEquation(args[1])))
case "mathml" where args.count == 2:
    print(MathMLWriter.mathML(loadEquation(args[1])))
default:
    fail(usage, code: 64)
}
