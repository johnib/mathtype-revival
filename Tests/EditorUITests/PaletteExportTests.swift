// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
import MathCore
import MathExport
@testable import EditorUI

/// Every character the toolbar can insert (palettes, small bar, tabs, tabbed-bar expressions,
/// symbol shortcuts), with the style it gets.
private var toolbarChars: [Char] {
    var out: [Char] = []
    func walk(_ items: [Item]) {
        for i in items {
            switch i {
            case .char(let c): out.append(c)
            case .template(let t): t.slots.forEach { walk($0.items) }
            }
        }
    }
    for item in PaletteCatalog.allItems {
        switch item.action {
        case .insert(let s, let style): out.append(Char(s, style: style))
        case .command(.symbol(let s, let style)): out.append(Char(s, style: style))
        case .command(.greekCharacter(let c)):
            if let s = c.unicodeScalars.first { out.append(Char(s, style: GreekLetters.style(for: s))) }
        case .expression(let id): walk(BarExpressions.items(for: id) ?? [])
        default: break
        }
    }
    for b in KeyBindingTable.standard.bindings {
        if case .symbol(let s, let style) = b.command { out.append(Char(s, style: style)) }
    }
    return out
}

/// #128: every toolbar character exports to ASCII LaTeX (pdfLaTeX takes no raw Unicode).
@Test(.noVisibleWindows) func everyToolbarCharacterExportsASCIILaTeX() {
    var seen = Set<String>()
    for c in toolbarChars {
        let out = LaTeXWriter.latex(Equation(root: Slot(items: [.char(c)])))
        guard seen.insert(out).inserted else { continue }
        let ascii = out.unicodeScalars.allSatisfy { $0.isASCII }
        #expect(ascii, "\(String(Character(c.scalar))) (U+\(String(c.scalar.value, radix: 16, uppercase: true))): \(out)")
        let words = LaTeXWriter.controlWords(in: out)
        #expect(words.allSatisfy(LaTeXWriter.knownCommands.contains), "\(out)")
    }
    #expect(seen.count > 100)
}
