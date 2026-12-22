// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import MathCore
import MathExport
import MathLayout

/// Each command: its arguments and what it does. The order is the order of the usage text.
let commands: KeyValuePairs = [
    "render": ("<eq.json> <out.pdf|out.png>",
               "lays out the equation JSON and writes a PDF (with the payload) or a PNG (4x)."),
    "dump": ("<in.pdf>", "prints the payload JSON of an equation PDF; the page size and the descent go to standard error."),
    "latex": ("<eq.json|eq.pdf>", "prints the equation as LaTeX (math mode, no $)."),
    "mathml": ("<eq.json|eq.pdf>", "prints the equation as presentation MathML."),
]

let inputNote = "An input can be a pipe, and - is the standard input."

let usage = """
usage: \(commands.map { "mtr \($0.key) \($0.value.0)" }.joined(separator: "\n       "))
       mtr --version
       mtr help [command] | -h | --help

\(commands.map { $0.key.padding(toLength: 8, withPad: " ", startingAt: 0) + $0.value.1 }.joined(separator: "\n"))

\(inputNote)
Add -h to a command for its usage.
"""

/// The usage of one command, for `mtr <command> -h`.
func usage(of command: String) -> String? {
    commands.first { $0.key == command }.map { "usage: mtr \($0.key) \($0.value.0)\n\n\($0.value.1)\n\(inputNote)" }
}

/// All of an input: a file, a pipe such as /dev/stdin or <(...), or the standard input for "-". `FileManager` and
/// `Data(contentsOf:)` refuse a pipe (#551).
func readInput(_ path: String) -> Data {
    let file = path == "-" ? .standardInput : FileHandle(forReadingAtPath: path)
    do {
        guard let file else { fail("cannot read \(path)") }
        return try file.readToEnd() ?? Data()
    } catch { fail("cannot read \(path)") }
}

/// An equation from a JSON file, or from the payload of one of our PDFs.
func loadEquation(_ path: String) -> Equation {
    let data = readInput(path)
    if data.starts(with: Data("%PDF".utf8)) {
        guard let contents = PDFReader.read(data) else { fail("no MTRV1 payload in \(path)") }
        return contents.equation
    }
    do { return try EquationCodec.decode(data) } catch { fail("\(path): \(error)") }
}

func note(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }

func fail(_ message: String, code: Int32 = 1) -> Never {
    note("mtr: " + message)
    exit(code)
}

let args = Array(CommandLine.arguments.dropFirst())
// Rendering needs STIX Two Math; without it, say so instead of crashing (#294).
if args.first == "render", let problem = MathFont.problem() { fail(problem) }
switch args.first {
case "help" where args.count == 1, "-h" where args.count == 1, "--help" where args.count == 1:
    print(usage)
case "help" where args.count == 2 && usage(of: args[1]) != nil:
    print(usage(of: args[1])!)
case "--version" where args.count == 1:
    print("mtr \(ReleaseVersion.version)")
case let command? where args.count == 2 && ["-h", "--help"].contains(args[1]) && usage(of: command) != nil:
    print(usage(of: command)!)
case "render" where args.count == 3:
    let output = URL(fileURLWithPath: args[2]), input = readInput(args[1])
    do {
        let equation = try EquationCodec.decode(input)
        // The equation's own styles, sizes and spacing (#516).
        let layout = LinearLayout(of: equation)
        switch output.pathExtension.lowercased() {
        case "pdf":
            let pdf = try PDFWriter.make(equation, layout: layout)
            try pdf.data.write(to: output)
            print("wrote \(output.path) \(pdf.size.width) x \(pdf.size.height) pt, descent \(pdf.descent)")
        case "png":
            try PNGWriter.make(equation, layout: layout).write(to: output)
            print("wrote \(output.path)")
        default:
            fail("output must end in .pdf or .png", code: 64)
        }
    } catch {
        fail("\(error)")
    }
case "dump" where args.count == 2:
    guard let contents = PDFReader.read(readInput(args[1])) else { fail("no MTRV1 payload in \(args[1])") }
    let json = (try? EquationCodec.encode(contents.equation, pretty: true)).map { String(decoding: $0, as: UTF8.self) } ?? "?"
    print(json)
    // Not on standard output: `mtr dump eq.pdf > eq.json` gives a file for `mtr render` (#516).
    note("source: \(contents.source.rawValue)")
    note("size: \(contents.size.width) x \(contents.size.height)")
    note("descent: \(contents.descent.map { "\($0)" } ?? "none")")
case "latex" where args.count == 2:
    let equation = loadEquation(args[1])
    print(LaTeXWriter.latex(equation, functions: equation.functions ?? AutoStyle.functionNames))
case "mathml" where args.count == 2:
    let equation = loadEquation(args[1])
    print(MathMLWriter.mathML(equation, functions: equation.functions ?? AutoStyle.functionNames))
default:
    fail(usage, code: 64)
}
