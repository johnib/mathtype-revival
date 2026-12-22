// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathExport
@testable import EditorUI

@MainActor
@Test(.noVisibleWindows) func editMenuHasCopyAsLaTeXAndMathMLAfterCopy() throws {
    let edit = try #require(MainMenu.make().item(withTitle: "Edit")?.submenu)
    let titles = edit.items.map(\.title)
    let copy = try #require(titles.firstIndex(of: "Copy"))
    #expect(titles[copy + 1] == CopyAsText.latexTitle)
    #expect(titles[copy + 2] == CopyAsText.mathMLTitle)
    #expect(edit.item(withTitle: CopyAsText.latexTitle)?.action == #selector(EditorWindowController.copyAsLaTeX(_:)))
}

@MainActor
@Test(.noVisibleWindows) func copyAsLaTeXAndMathMLWriteTextToTheHostPasteboard() throws {
    _ = NSApplication.shared
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let c = EditorWindowController(host: StandaloneHost(pasteboard: pb))
    let latex = try #require(MainMenu.make().item(withTitle: "Edit")?.submenu?.item(withTitle: CopyAsText.latexTitle))
    #expect(!c.validateMenuItem(latex)) // empty equation
    c.equationView.insertText("x+1", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(c.validateMenuItem(latex))
    c.copyAsLaTeX(nil)
    #expect(pb.string(forType: .string) == "x+1")
    c.copyAsMathML(nil)
    #expect(pb.string(forType: .string) == MathMLWriter.mathML(c.equationView.state.equation))
    #expect(pb.string(forType: .string)?.hasPrefix("<math ") == true)
}
