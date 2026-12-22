// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import EditorUI
import Foundation
import MathCore
import MathExport
import Testing
@testable import PagesBridge

/// Manual screen test for #130 (not in CI): with Pages in front and a caret in an empty
/// document, puts one equation per palette through the real native-equation fallback and
/// writes what happened to MTR_LIVE_PAGES_OUT. Run with MTR_LIVE_PAGES=1.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["MTR_LIVE_PAGES"] == "1"))
func livePagesFallbackOnePerPalette() async throws {
    LiveSystem.turnOn() // real keys and the real clipboard, for this test only
    var lines: [String] = []
    for palette in PaletteCatalog.symbolPalettes + PaletteCatalog.templatePalettes {
        var items: [Item] = []
        for item in palette.items {
            switch item.action {
            case .insert(let s, let style): items.append(.char(Char(s, style: style)))
            case .command(let c):
                if case .greekCharacter(let g) = c, let s = g.unicodeScalars.first {
                    items.append(.char(Char(s, style: GreekLetters.style(for: s))))
                } else if let k = EquationView.templateKind(for: c) {
                    items.append(.template(Template(k, Array(repeating: Slot(text: "x"), count: k.slotCount))))
                }
            default: break
            }
        }
        guard !items.isEmpty else { continue }
        let eq = Equation(root: Slot(items: items))
        let pages = PagesLaTeX.make(eq)
        let host = try PagesHost()
        do {
            try await host.insertNativeEquation(eq)
            lines.append("OK\t\(palette.id)\t\(pages.latex)")
        } catch {
            lines.append("FAIL\t\(palette.id)\t\(error)\t\(pages.latex)")
        }
        try await Task.sleep(for: .milliseconds(500))
    }
    let out = ProcessInfo.processInfo.environment["MTR_LIVE_PAGES_OUT"] ?? NSTemporaryDirectory() + "f130-live.tsv"
    try lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
}
