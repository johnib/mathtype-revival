import Foundation

let usage = """
usage: mtr render <eq.json> <out.pdf|out.png>
       mtr dump <in.pdf>

Not implemented yet (milestone M1).
"""

let args = CommandLine.arguments.dropFirst()
if args.first == "-h" || args.first == "--help" {
    print(usage)
    exit(0)
}
FileHandle.standardError.write(Data((usage + "\n").utf8))
exit(64) // EX_USAGE
