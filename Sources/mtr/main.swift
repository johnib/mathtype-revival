import Foundation
import MathCore
import MathExport

let usage = """
usage: mtr render <eq.json> <out.pdf|out.png>
       mtr dump <in.pdf>

render  lays out the equation JSON and writes a PDF (with the payload) or a PNG (4x).
dump    prints the payload JSON, the page size and the descent of an equation PDF.
"""

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data(("mtr: " + message + "\n").utf8))
    exit(code)
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "-h", "--help":
    print(usage)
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
default:
    fail(usage, code: 64)
}
