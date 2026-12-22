// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import Testing
@testable import EditorUI

// Counts and order from docs/reference/mathtype6-mac-ui.md sections 2 and 3.

@Test(.noVisibleWindows) func symbolPaletteOrderAndCounts() {
    let p = PaletteCatalog.symbolPalettes
    #expect(p.map(\.id) == ["relational", "spaces", "embellishments", "operators", "arrows",
                            "logical", "setTheory", "miscellaneous", "greekLower", "greekUpper"])
    // Embellishments: the reference lists 37 items (and says 35, see issue #38); MathType 7 has 37.
    #expect(p.map(\.items.count) == [18, 11, 37, 16, 26, 8, 12, 35, 28, 24])
    #expect(p.allSatisfy { $0.kind == .symbol })
}

@Test(.noVisibleWindows) func templatePaletteOrderAndCounts() {
    let p = PaletteCatalog.templatePalettes
    #expect(p.count == 10) // 10, not 9: the 10th is Boxes
    #expect(p.map(\.id) == ["fences", "fractions", "scripts", "sums", "integrals",
                            "bars", "labeledArrows", "products", "matrices", "boxes"])
    #expect(p.map(\.items.count) == [35, 9, 15, 5, 26, 20, 27, 20, 12, 5])
    #expect(p.allSatisfy { $0.kind == .template })
}

@Test(.noVisibleWindows) func verifiedGridsHaveTheirShape() {
    let operators = PaletteCatalog.symbolPalettes[3]
    #expect(operators.columns == 4 && operators.gridConfidence == .verified)
    #expect(operators.items.prefix(4).map(\.icon) == ["±", "∓", "×", "∗"].map { PaletteIcon.text($0) })
    let misc = PaletteCatalog.symbolPalettes[7]
    #expect(misc.columns == 5 && misc.items.count == 5 * 7 && misc.gridConfidence == .verified)
}

@Test(.noVisibleWindows) func buttonFacesShowTheReferenceSymbols() {
    let faces = PaletteCatalog.symbolPalettes.map(\.face)
    #expect(faces[0] == .text("≤≠≈"))
    #expect(faces[3] == .text("±•⊗"))
    #expect(faces[4] == .text("→⇔↓"))
    #expect(faces[5] == .text("∴∀∃"))
    #expect(faces[6] == .text("∉∩⊂"))
    #expect(faces[8] == .text("λωθ"))
    #expect(faces[9] == .text("ΛΩΘ"))
}

@Test(.noVisibleWindows) func smallBarAndTabs() {
    #expect(PaletteCatalog.smallBar.count == 18)
    #expect(PaletteCatalog.smallBar.first?.name == "Pi")
    #expect(PaletteCatalog.smallBar.last?.action == .command(.subSuperscript))
    let tabs = PaletteCatalog.tabs
    #expect(tabs.map(\.name) == ["Algebra", "Derivs", "Statistics", "Matrices", "Sets", "Trig",
                                 "Geometry", "Tab 8", "Tab 9"])
    #expect(tabs[0].confidence == .verified && tabs[0].large.count == 6 && tabs[0].small.count == 14)
    // Sets, Trig, Geometry: best-guess contents (no public source), marked in the data.
    #expect(tabs[4...6].allSatisfy { $0.confidence == .bestGuess && $0.large.count == 6 && !$0.small.isEmpty })
    #expect(tabs[7...8].allSatisfy { $0.large.isEmpty && $0.small.isEmpty })
    #expect(tabs.allSatisfy { $0.large.count <= 8 }) // the large bar holds at most 8
}

@Test(.noVisibleWindows) func noEmptyPalette() {
    for p in PaletteCatalog.symbolPalettes + PaletteCatalog.templatePalettes {
        #expect(!p.items.isEmpty, "\(p.id)")
        #expect(p.columns > 0)
        #expect(p.items.allSatisfy { !$0.name.isEmpty }, "\(p.id)")
    }
}

/// The editor's template commands (everything a template shortcut can send).
private func isTemplateCommand(_ c: EditorCommand) -> Bool {
    switch c {
    case .fraction, .reducedFraction, .diagonalFraction, .slashFraction, .squareRoot, .nthRoot,
         .superscript, .subscript, .subSuperscript, .parentheses, .brackets, .braces, .absoluteValue,
         .sumWithLimits, .integralWithLimits, .matrix, .matrixDialog, .vectorDialog, .template:
        return true
    default:
        return false
    }
}

@Test(.noVisibleWindows) func templateItemsSendTemplateCommandsOrArePending() {
    for p in PaletteCatalog.templatePalettes {
        for item in p.items {
            switch item.action {
            case .command(let c): #expect(isTemplateCommand(c), "\(item.name) -> \(c)")
            case .pending(let id): #expect(!id.isEmpty)
            case .insert: Issue.record("template item \(item.name) inserts a character")
            case .expression: Issue.record("template item \(item.name) inserts an expression")
            }
        }
    }
}

@Test(.noVisibleWindows) func everyTemplateShortcutCommandHasAPaletteItem() {
    let paletteCommands = Set(PaletteCatalog.templatePalettes.flatMap(\.items).compactMap(\.action.command))
    for b in KeyBindingTable.standard.bindings where isTemplateCommand(b.command) {
        #expect(paletteCommands.contains(b.command), "no palette item for \(b.command)")
    }
}

@Test(.noVisibleWindows) func pendingIdsAreUnique() {
    var seen = Set<String>()
    for p in PaletteCatalog.symbolPalettes + PaletteCatalog.templatePalettes {
        for item in p.items {
            if case .pending(let id) = item.action { #expect(seen.insert(id).inserted, "duplicate \(id)") }
        }
    }
}

@Test(.noVisibleWindows) func tooltipShortcutsMatchKeyBindings() {
    let table = KeyBindingTable.standard
    var checked = 0
    for item in PaletteCatalog.allItems {
        let shortcut = PaletteShortcuts.shortcut(for: item.action)
        switch item.action {
        case .command(.greekCharacter(let c)):
            let latin = try! #require(GreekKeyMap.reverse[c])
            let stroke = KeyStroke.letter(Character(latin.lowercased()), latin.isUppercase ? .shift : [])
            #expect(shortcut == PaletteShortcuts.format([table.greekPrefix, stroke]))
            // The stroke really types this Greek letter.
            #expect(GreekKeyMap.greek(for: latin) == c)
        case .command(let c):
            let binding = table.bindings.first { $0.command == c }
            #expect(shortcut == binding.map { PaletteShortcuts.format($0.sequence) }, "\(item.name)")
        default:
            #expect(shortcut == nil)
        }
        if let shortcut { #expect(PaletteShortcuts.label(for: item) == "\(item.name)  \(shortcut)"); checked += 1 }
        else { #expect(PaletteShortcuts.label(for: item) == item.name) }
    }
    #expect(checked > 30)
    let fraction = PaletteCatalog.templatePalettes[1].items[0]
    #expect(PaletteShortcuts.label(for: fraction) == "Full-size fraction  ⌘F")
    let m22 = PaletteCatalog.templatePalettes[8].items[2]
    #expect(PaletteShortcuts.label(for: m22) == "2 by 2 matrix  ⌃M, 2")
}

@MainActor
@Test(.noVisibleWindows) func iconsRenderNonEmptyImages() throws {
    var icons = (PaletteCatalog.symbolPalettes + PaletteCatalog.templatePalettes).map(\.face)
    icons += PaletteCatalog.allItems.map(\.icon)
    for icon in Set(icons) {
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 32,
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        PaletteIconRenderer.image(icon, size: CGSize(width: 40, height: 32), pointSize: 16)
            .draw(in: NSRect(x: 0, y: 0, width: 40, height: 32))
        NSGraphicsContext.restoreGraphicsState()
        var inked = 0
        for x in 0..<40 { for y in 0..<32 where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.3 { inked += 1 } }
        #expect(inked > 3, "icon draws nothing: \(icon)")
    }
}
