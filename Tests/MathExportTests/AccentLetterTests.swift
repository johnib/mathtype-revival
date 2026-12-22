// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
import MathCore
@testable import MathExport

// #589: a letter that has its accent in it (ȳ, ŷ, é) was itself in the LaTeX, which math mode does not take.

private func eq(_ text: String, _ style: Style? = nil) -> Equation {
    Equation(root: Slot(items: text.unicodeScalars.map { .char(Char($0, style: style)) }))
}
private func latex(_ text: String, _ style: Style? = nil) -> String { LaTeXWriter.latex(eq(text, style)) }

@Test func aLetterWithItsAccentIsACommandInMath() {
    #expect(latex("\u{233}=\u{177}+1") == "\\bar{y}=\\hat{y}+1")
    #expect(latex("\u{E2}\u{F1}\u{17C}\u{FC}\u{103}\u{E9}\u{E8}\u{10D}\u{E5}")
            == "\\hat{a}\\tilde{n}\\dot{z}\\ddot{u}\\breve{a}\\acute{e}\\grave{e}\\check{c}\\mathring{a}")
    // The accent is in the place of the dot.
    #expect(latex("\u{12B}\u{135}\u{1F0}") == "\\bar{\\imath}\\hat{\\jmath}\\check{\\jmath}")
    #expect(latex("\u{3AC}\u{3CB}") == "\\acute{\\alpha}\\ddot{\\upsilon}")
    #expect(latex("\u{233}", .variable) == "\\bar{y}")
    // With a mark of the palette, a prime, a script and a color.
    let y = Char("\u{233}", embellishments: [.prime], color: EquationColor(red: 255, green: 0, blue: 0))
    #expect(LaTeXWriter.latex(Slot(items: [.char(y), .template(Template(.superscript, [Slot(text: "2")]))]))
            == "{\\color[RGB]{255,0,0}\\bar{y}'}^{2}")
}

@Test func aLetterWithItsAccentInEachStyle() {
    #expect(latex("caf\u{E9}", .text) == "\\text{caf\u{E9}}", "text takes the letter")
    #expect(latex("a\u{233}b\u{12B}", .vectorMatrix) == "\\mathbf{a}\\bar{\\mathbf{y}}\\mathbf{b}\\bar{\\boldsymbol{\\imath}}")
    #expect(latex("caf\u{E9}", .function) == "\\mathrm{caf\\acute{e}}")
    #expect(latex("\u{233}", .function) == "\\bar{\\mathrm{y}}")
}

/// Two accents, an accent with no command, and other alphabets.
@Test(arguments: ["\u{1D6}", "\u{151}", "\u{E7}", "\u{1E0D}", "\u{439}", "\u{390}", "\u{3CC}", "\u{F8}"])
func otherLettersStayAsTheyAre(_ letter: String) {
    #expect(latex(letter) == letter)
}

/// TeX entry reads each one back to the same letter, or to the letter with the mark of the palette.
@Test func eachLetterReadsBack() throws {
    var count = 0
    for value in [0xC0...0x24F, 0x370...0x3FF, 0x1E00...0x1EFF, 0x1F00...0x1FFF].joined() {
        guard let s = Unicode.Scalar(UInt32(value)), LaTeXWriter.accented(s) != nil else { continue }
        count += 1
        for style in [nil, Style.vectorMatrix, .function] {
            let tex = LaTeXWriter.latex(eq(String(Character(s)), style))
            #expect(tex.unicodeScalars.allSatisfy(\.isASCII) && TeXReader.problem(in: tex) == nil, "\(tex)")
            #expect(LaTeXWriter.controlWords(in: tex).allSatisfy(LaTeXWriter.knownCommands.contains), "\(tex)")
            let items = try #require(TeXReader.items(tex))
            #expect(LaTeXWriter.latex(Equation(root: Slot(items: items))) == tex, "\(tex)")
            let c = try #require(items.first?.char)
            #expect(items.count == 1 && (style == nil || c.style == style), "\(tex)")
            guard let mark = c.embellishments.first else {
                #expect(String(Character(c.scalar)).precomposedStringWithCanonicalMapping
                        == String(Character(s)).precomposedStringWithCanonicalMapping, "\(tex)")
                continue
            }
            let combining = try #require(TeXReader.combining[mark])
            #expect(c.embellishments.count == 1 && String(Character(c.scalar)) + String(combining) == String(Character(s)), "\(tex)")
        }
    }
    #expect(count > 150, "\(count) letters")
}

@Test func theReaderComposesOnlyWhatUnicodeHas() {
    #expect(TeXReader.items("\\acute{e}\\imath\\jmath")?.map { $0.char?.scalar } == ["\u{E9}", "\u{131}", "\u{237}"])
    #expect(TeXReader.items("\\tilde{\\text{\u{131}}}") == [.char(Char("\u{131}", style: .text, embellishments: [.tilde]))])
    // \acute{x} has no letter, and the palette has no such mark: an unknown command, as before.
    #expect(TeXReader.problem(in: "\\acute{x}") == .unknownCommand("\\acute"))
    #expect(TeXReader.items("\\acute{x}").map { Slot(items: $0).linearText } == "\\acutex")
    #expect(TeXReader.problem(in: "\\acute{") != nil)
    // \bar{y} is the y with the mark, as from the palette, and \vec{\imath} the i with no dot.
    #expect(TeXReader.items("\\bar{y}\\vec{\\imath}") == [.char(Char("y", embellishments: [.overBar])),
                                                         .char(Char("\u{131}", embellishments: [.rightArrow]))])
}

/// Pages does not take a letter outside ASCII in math, and no \mathring.
@Test func theLaTeXForPagesHasTheAccents() {
    let p = PagesLaTeX.make(eq("\u{233}\u{E9}\u{E5}\u{12B}"))
    #expect(p.latex == "\\bar{y}\\acute{e}\\overset{\\circ}{a}\\bar{\\imath}" && p.unsupported.isEmpty)
}
