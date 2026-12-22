// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Foundation
import Testing
import MathCore
import MathLayout
import MathExport

/// Property 1: JSON encode -> decode gives the same equation, for format versions 1-4.
@Test(arguments: Seeds.chunks)
func jsonRoundTrip(chunk: Int) {
    checkProperty("JSON round trip", seeds: Seeds.chunk(chunk, of: Seeds.chunks.count)) { eq in
        do {
            let data = try EquationCodec.encode(eq)
            let back = try EquationCodec.decode(data)
            if back != eq { return "decoded equation differs: \(back.json)" }
            // Encoding is deterministic (sorted keys): a second pass gives the same bytes.
            if try EquationCodec.encode(back) != data { return "re-encoded JSON differs" }
            if Payload.decode(try Payload.encode(eq)) != eq { return "payload round trip differs" }
            return nil
        } catch {
            return "threw \(error)"
        }
    }
}

/// Layout and PDF run one case at a time, like the app (main thread only). Ten threads of
/// font lookups once stalled on the font server (#108); fonts are cached and warmed now, and
/// `parallelLayoutDoesNotStall` checks the parallel case. Serial is as fast here (no contention).
@Suite(.serialized) struct LayoutProperties {
    /// Property 2: PDF export -> reader gives the same equation; the descent is the layout
    /// descent (deepest of advance box and ink) rounded up to whole points (PDFExport.swift, #34).
    @Test(arguments: Seeds.chunks)
    func pdfRoundTripAndDescent(chunk: Int) {
        #expect(FontWarmup.done)
        let engine = LinearLayout()
        checkProperty("PDF round trip", seeds: Seeds.chunk(chunk, of: Seeds.chunks.count), crashes: KnownIssues.layoutCrashes) { eq in
            do {
                let pdf = try PDFWriter.make(eq, layout: engine)
                guard let back = PDFReader.read(pdf.data) else { return "reader found no payload" }
                if back.equation != eq { return "read equation differs: \(back.equation.json)" }
                if back.source != .info { return "payload read from \(back.source), not the Info dict" }
                if back.descent != pdf.descent { return "XMP descent \(String(describing: back.descent)) != \(pdf.descent)" }
                if back.size != pdf.size { return "mediaBox \(back.size) != \(pdf.size)" }
                let row = engine.layout(eq.root)
                let expected = ceil(max(row.descent, -Double(row.inkBounds.minY)))
                if pdf.descent != expected { return "descent \(pdf.descent) != ceil(layout descent) \(expected)" }
                if pdf.descent != pdf.descent.rounded() || pdf.descent < row.descent {
                    return "descent \(pdf.descent) is not whole points >= \(row.descent)"
                }
                return nil
            } catch {
                return "PDFWriter threw \(error)"
            }
        }
    }

    /// Property 5: layout never produces NaN, infinite or negative sizes.
    @Test(arguments: Seeds.chunks)
    func layoutSizesAreFiniteAndNonNegative(chunk: Int) {
        #expect(FontWarmup.done)
        let engine = LinearLayout()
        checkProperty("layout sizes", seeds: Seeds.chunk(chunk, of: Seeds.chunks.count), crashes: KnownIssues.layoutCrashes) { eq in
            let row = engine.layout(eq.root)
            if !isSane(row.width) || !isSane(row.ascent) || !isSane(row.descent) {
                return "row width \(row.width) ascent \(row.ascent) descent \(row.descent)"
            }
            if !isFinite(row.inkBounds) { return "ink bounds \(row.inkBounds)" }
            if row.caretX.count != eq.root.items.count + 1 { return "caretX has \(row.caretX.count) gaps" }
            if row.caretX.contains(where: { !$0.isFinite }) { return "caretX \(row.caretX)" }
            if row.slots.count != eq.slotPaths.count { return "\(row.slots.count) slot frames for \(eq.slotPaths.count) slots" }
            for f in row.slots {
                if !isSane(f.width) || !isSane(f.ascent) || !isSane(f.descent) || !f.origin.x.isFinite || !f.origin.y.isFinite {
                    return "slot \(f.path.steps.map { "\($0.item).\($0.slot)" }) width \(f.width) ascent \(f.ascent) descent \(f.descent) origin \(f.origin)"
                }
                if f.caretX.contains(where: { !$0.isFinite }) { return "slot caretX \(f.caretX)" }
            }
            for r in row.runs where !isSane(r.advance) || !r.x.isFinite || !r.y.isFinite || !isSane(r.ascent) || !isSane(r.descent) {
                return "glyph run advance \(r.advance) at (\(r.x), \(r.y))"
            }
            for r in row.rules where !isFinite(r.rect) || r.rect.width < 0 || r.rect.height < 0 { return "rule \(r.rect)" }
            for g in row.glyphs where !isFinite(g.bounds) || !g.origin.x.isFinite || !g.origin.y.isFinite { return "stretched glyph \(g.bounds)" }
            for s in row.strokes where !s.from.x.isFinite || !s.from.y.isFinite || !s.to.x.isFinite || !s.to.y.isFinite || !isSane(s.width) {
                return "stroke \(s)"
            }
            return nil
        }
    }
}

// MARK: Property 3: LaTeX and MathML

/// Problems with LaTeX output: unbalanced braces, \left/\right or \begin/\end, unescaped
/// special characters, unknown control words, and `&` outside matrix cell breaks.
func latexProblems(_ s: String, expectedAmpersands: Int) -> String? {
    let a = Array(s.unicodeScalars)
    enum Open: Equatable { case brace, left, begin(String) }
    var stack: [Open] = []
    var ampersands = 0
    var i = 0
    func isLetter(_ c: Unicode.Scalar) -> Bool { (0x41...0x5A).contains(c.value) || (0x61...0x7A).contains(c.value) }
    func word(at j: Int) -> (String, Int) {
        var k = j
        while k < a.count, isLetter(a[k]) { k += 1 }
        return (String(String.UnicodeScalarView(a[j..<k])), k)
    }
    let known = LaTeXWriter.knownCommands
    while i < a.count {
        let c = a[i]
        switch c {
        case "\\":
            guard i + 1 < a.count else { return "trailing backslash" }
            if isLetter(a[i + 1]) {
                let (w, end) = word(at: i + 1)
                if !known.contains(w) { return "unknown control word \\\(w)" }
                // A Unicode letter right after a control word joins it in XeLaTeX (\inℝ, #118).
                if end < a.count, !a[end].isASCII, a[end].properties.isAlphabetic {
                    return "control word \\\(w) joined to '\(a[end])'"
                }
                i = end
                switch w {
                case "left", "right", "middle":
                    // A delimiter follows: a control sequence, or one character that is not a brace or special.
                    guard i < a.count else { return "\\\(w) at the end" }
                    if a[i] == "\\" {
                        guard i + 1 < a.count else { return "\\\(w)\\ at the end" }
                        if isLetter(a[i + 1]) {
                            let (d, e) = word(at: i + 1)
                            if !known.contains(d) { return "unknown delimiter \\\(d)" }
                            i = e
                        } else {
                            i += 2
                        }
                    } else {
                        if "{}%#&$~^_ ".unicodeScalars.contains(a[i]) || isLetter(a[i]) {
                            return "bad \\\(w) delimiter '\(a[i])'"
                        }
                        i += 1
                    }
                    if w == "left" { stack.append(.left) }
                    if w == "right" {
                        guard stack.last == .left else { return "\\right without \\left" }
                        stack.removeLast()
                    }
                    if w == "middle", !stack.contains(.left) { return "\\middle outside \\left...\\right" }
                case "begin", "end":
                    guard i < a.count, a[i] == "{" else { return "\\\(w) without {name}" }
                    let (env, e) = word(at: i + 1)
                    guard e < a.count, a[e] == "}" else { return "\\\(w) with a bad name" }
                    i = e + 1
                    if w == "begin" { stack.append(.begin(env)) } else {
                        guard stack.last == .begin(env) else { return "\\end{\(env)} does not match" }
                        stack.removeLast()
                    }
                default: break
                }
            } else {
                i += 2 // control symbol: \{ \} \\ \% \  \| ...
            }
        case "{": stack.append(.brace); i += 1
        case "}":
            guard stack.last == .brace else { return "unbalanced } at \(i)" }
            stack.removeLast(); i += 1
        case "%", "#", "$", "~": return "unescaped '\(c)'"
        case "&": ampersands += 1; i += 1
        default: i += 1
        }
    }
    if !stack.isEmpty { return "unclosed \(stack)" }
    if ampersands != expectedAmpersands { return "\(ampersands) bare & but \(expectedAmpersands) matrix cell breaks" }
    return nil
}

/// Errors that TeX finds in output with balanced braces (#503): two superscripts or two subscripts on
/// one base, and a row that starts with `[` or `*`, which `\\\\` reads as its own argument. A small copy of
/// how TeX reads math, independent of the writer.
func texProblem(_ s: String) -> String? {
    let a = Array(s.unicodeScalars)
    var i = 0
    func isLetter(_ c: Unicode.Scalar) -> Bool { (0x41...0x5A).contains(c.value) || (0x61...0x7A).contains(c.value) }
    /// Skips a group, from its `{` (for \text, where `'` is a plain character).
    func skipGroup() {
        var depth = 0
        while i < a.count {
            if a[i] == "\\" { i += 2; continue }
            if a[i] == "{" { depth += 1 } else if a[i] == "}" { depth -= 1 }
            i += 1
            if depth == 0 { return }
        }
    }
    /// The start of a row or an aligned body.
    func rowStart(_ after: String) -> String? {
        var j = i
        while j < a.count, a[j] == " " { j += 1 }
        return j < a.count && (a[j] == "[" || a[j] == "*") ? "\(after) reads '\(a[j])' as its argument" : nil
    }
    func list(inGroup: Bool) -> String? {
        var sub = false, sup = false, prime = false // of the base so far; prime: directly after a '
        while i < a.count {
            let c = a[i]
            switch c {
            case " ": i += 1
            case "'":
                if sup, !prime { return "double superscript (') at \(i)" }
                sup = true; prime = true; i += 1
            case "^", "_":
                if c == "^", sup, !prime { return "double superscript at \(i)" }
                if c == "_", sub { return "double subscript at \(i)" }
                if c == "^" { sup = true } else { sub = true }
                prime = false
                i += 1
                guard i < a.count, a[i] == "{" else { return "a script without a group at \(i)" }
                i += 1
                if let p = list(inGroup: true) { return p }
            case "{":
                i += 1
                if let p = list(inGroup: true) { return p }
                sub = false; sup = false; prime = false
            case "}":
                i += 1
                return inGroup ? nil : "} without {"
            case "\\":
                var j = i + 1
                while j < a.count, isLetter(a[j]) { j += 1 }
                let word = String(String.UnicodeScalarView(a[(i + 1)..<j]))
                if word.isEmpty {
                    let symbol = a[i + 1]
                    i += 2
                    if symbol == "\\", let p = rowStart("a line break") { return p }
                } else {
                    i = j
                    if word == "limits" || word == "nolimits" { continue }
                    if word == "text" { skipGroup() }
                    if word == "mathchar" { i += 3 } // '26: octal
                    if word == "begin" {
                        let from = i
                        skipGroup()
                        if String(String.UnicodeScalarView(a[from..<i])) == "{aligned}", let p = rowStart("aligned") { return p }
                    }
                }
                sub = false; sup = false; prime = false
            default:
                sub = false; sup = false; prime = false; i += 1
            }
        }
        return nil
    }
    return list(inGroup: false)
}

@Test func theTeXCheckFindsErrors() {
    for bad in ["x^{2}^{3}", "x^{2}'", "x'_{i}^{2}", "x_{i}'_{j}", "\\frac{x^{2}^{3}}{2}", "a\\\\[0,1]", "a\\\\ *b", "x^{2} ^{3}",
                "\\begin{aligned}[a]", "\\sum\\limits_{i}^{n} ^{\\circ}"] {
        #expect(texProblem(bad) != nil, "\(bad)")
    }
    for good in ["x^{2}_{i}", "x''^{2}", "x'^{2}", "x^{2}{}'", "{x^{2}}^{3}", "a\\\\{}[0,1]", "\\text{a'b'}'", "x^{2}y^{3}",
                 "{\\mathchar'26\\mkern-9mu\\lambda}'", "\\begin{array}[t]{l}[a]\\\\b\\end{array}"] {
        #expect(texProblem(good) == nil, "\(good)")
    }
}

extension HAlignment {
    /// The array column spec: Align At = / . is a split column pair (#164).
    var latexColumn: String {
        switch self {
        case .left: "l"
        case .center: "c"
        case .right: "r"
        case .equals, .decimal: "r@{}l"
        }
    }
}

/// Checks that a string is well-formed XML.
final class XMLCheck: NSObject, XMLParserDelegate {
    var error: String?
    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        error = "\(parseError.localizedDescription) at line \(parser.lineNumber) col \(parser.columnNumber)"
    }
    static func problem(_ xml: String) -> String? {
        let p = XMLParser(data: Data(xml.utf8))
        let d = XMLCheck()
        p.delegate = d
        return p.parse() ? nil : (d.error ?? "XML parse failed")
    }
}

@Test(arguments: Seeds.chunks)
func latexIsBalancedAndEscaped(chunk: Int) {
    checkProperty("LaTeX", seeds: Seeds.chunk(chunk, of: Seeds.chunks.count), known: KnownIssues.latex) { eq in
        let out = LaTeXWriter.latex(eq)
        // Cell breaks, plus one per line of each Align At = / . column (#164).
        let cells = eq.allTemplates.reduce(0) { n, t in
            switch t.kind {
            case .matrix(let r, let c): return n + r * (c - 1) + r * (0..<c).filter { t.alignment(column: $0).splits }.count
            case .pile: return n + (t.alignment().splits ? t.slots.count : 0)
            default: return n
            }
        }
        if let p = latexProblems(out, expectedAmpersands: cells) ?? texProblem(out) { return "\(p) in: \(out)" }
        let pages = LaTeXWriter.latex(eq.root, pages: true)
        if let p = texProblem(pages) { return "\(p) in the LaTeX for Pages: \(pages)" }
        // Column alignments survive (#121): a matrix with a non-centered column and every
        // pile are an array with one l / c / r per column.
        for t in eq.allTemplates {
            let spec: String
            switch t.kind {
            case .matrix(_, let c):
                let a = (0..<c).map { t.alignment(column: $0) }
                guard a.contains(where: { $0 != .center }) || t.verticalAlignment != .center
                        || !t.columnLines.isEmpty || !t.rowLines.isEmpty else { continue }
                spec = a.indices.map { a[$0].latexColumn + ($0 < c - 1 && t.columnLine($0) != .none ? "|" : "") }.joined()
            case .pile: spec = t.alignment().latexColumn
            default: continue
            }
            let position = t.verticalAlignment == .top ? "[t]" : t.verticalAlignment == .bottom ? "[b]" : ""
            let begin = "\\begin{array}\(position){\(spec)}"
            if !out.contains(begin) { return "no \(begin) for \(t.kind) in: \(out)" }
        }
        return nil
    }
}

@Test(arguments: Seeds.chunks)
func mathMLIsWellFormedXML(chunk: Int) {
    checkProperty("MathML", seeds: Seeds.chunk(chunk, of: Seeds.chunks.count), known: KnownIssues.mathML) { eq in
        let out = MathMLWriter.mathML(eq)
        if let p = XMLCheck.problem(out) { return "\(p) in: \(out)" }
        // Column alignments survive (#128), as in the LaTeX property.
        for t in eq.allTemplates {
            let names: [HAlignment]
            switch t.kind {
            case .matrix(let r, let c):
                names = (0..<c).map { t.alignment(column: $0) }
                guard names.contains(where: { $0 != .center }) || t.verticalAlignment != .center
                        || (0..<r).contains(where: { t.rowAlignment($0) != .baseline })
                        || !t.columnLines.isEmpty || !t.rowLines.isEmpty || t.equalColumnWidths || t.equalRowHeights
                else { continue }
            case .pile: names = [t.alignment()]
            default: continue
            }
            // Align At = / . is a right / left column pair (#164).
            let columns = names.flatMap { $0.splits ? ["right", "left"] : [$0.rawValue] }
            let attr = "<mtable columnalign=\"\(columns.joined(separator: " "))\""
            if !out.contains(attr) { return "no \(attr) for \(t.kind) in: \(out)" }
        }
        return nil
    }
}
