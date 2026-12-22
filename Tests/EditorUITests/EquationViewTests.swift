// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathExport
@testable import EditorUI

@MainActor
private func makeView() -> EquationView {
    EquationView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
}

@MainActor
@Test(.noVisibleWindows) func textInputAndCommandsEditTheEquation() {
    let v = makeView()
    v.insertText("sin x + 2y = 3", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(v.accessibilityValue() as? String == "sinx+2y=3")
    v.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
    #expect(v.accessibilityValue() as? String == "sinx+2y=")
    v.doCommand(by: #selector(NSResponder.scrollToBeginningOfDocument(_:))) // Home key
    #expect(v.state.cursor.index == 0)
    v.doCommand(by: #selector(NSResponder.moveRight(_:)))
    v.doCommand(by: #selector(NSResponder.deleteForward(_:)))
    #expect(v.accessibilityValue() as? String == "snx+2y=")
    v.doCommand(by: #selector(NSResponder.scrollToEndOfDocument(_:))) // End key
    #expect(v.state.cursor.index == 7)
}

@MainActor
@Test(.noVisibleWindows) func caretRectFollowsLayoutAtZoom() {
    let v = makeView()
    v.insertText("xy", replacementRange: NSRange(location: NSNotFound, length: 0))
    let o = v.baselineOrigin
    #expect(v.caretRect.minX == (o.x + CGFloat(v.row.caretX[2]) * 2).rounded(.down))
    #expect(abs(v.caretRect.height - CGFloat(v.row.ascent + v.row.descent) * 2) < 1e-9)
    #expect(abs(v.caretRect.minY - (o.y - CGFloat(v.row.descent) * 2)) < 1e-9)
    v.doCommand(by: #selector(NSResponder.moveLeft(_:)))
    #expect(v.caretRect.minX == (o.x + CGFloat(v.row.caretX[1]) * 2).rounded(.down))
}

@MainActor
@Test(.noVisibleWindows) func clickPlacesCaretAtNearestGap() {
    let v = makeView()
    v.insertText("xyz", replacementRange: NSRange(location: NSNotFound, length: 0))
    let o = v.baselineOrigin
    for i in 0...3 {
        let p = CGPoint(x: o.x + CGFloat(v.row.caretX[i]) * v.zoom + 0.5, y: o.y)
        #expect(v.index(at: p) == i)
    }
}

@MainActor
@Test(.noVisibleWindows) func statusShowsStyleAndSizeLeftOfCaret() {
    var s = EditorState()
    s.insert(text: "sinx2")
    #expect(StatusText.make(state: s, zoom: 2) == "Style: Number    Size: Full = 12    Zoom: 200%    Color: ■ Black")
    s.apply(.moveLeft)
    #expect(StatusText.make(state: s, zoom: 2).hasPrefix("Style: Variable "))
    s.apply(.moveLeft)
    #expect(StatusText.make(state: s, zoom: 2).hasPrefix("Style: Function "))
    s.apply(.moveHome)
    #expect(StatusText.make(state: s, zoom: 2).hasPrefix("Style: Math "))
}

@MainActor
@Test(.noVisibleWindows) func copyGoesThroughHostToPasteboard() throws {
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let c = EditorWindowController(host: StandaloneHost(pasteboard: pb))
    c.equationView.insertText("x+1", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.equationView.copy(nil)
    let pdfData = try #require(pb.data(forType: .pdf))
    let back = try #require(PDFReader.read(pdfData))
    #expect(back.equation == c.withDefinitions(c.equationView.state.equation))
    #expect(pb.data(forType: .rtfd) != nil)
}

@MainActor
@Test(.noVisibleWindows) func rtfdHasPDFAttachmentAndTrailingZeroWidthSpace() throws {
    let pdf = try PDFWriter.make(Equation(root: Slot(text: "y")))
    let rtfd = try #require(EquationClipboard.rtfd(for: pdf))
    let s = try #require(NSAttributedString(rtfd: rtfd, documentAttributes: nil))
    #expect(s.length == 2)
    #expect(s.string.hasSuffix("\u{200B}"))
    let att = try #require(s.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)
    #expect(att.fileWrapper?.regularFileContents == pdf.data)
    #expect(att.fileWrapper?.preferredFilename?.hasSuffix(".pdf") == true)
}

@MainActor
@Test(.noVisibleWindows) func shortcutsRunThroughTheKeyHandler() {
    let c = EditorWindowController()
    let v = c.equationView
    c.window?.makeFirstResponder(v)
    v.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    // Cmd+G, then a: one Greek letter.
    #expect(v.performKeyEquivalent(with: Keys.letter("g", .command)))
    #expect(c.statusLabel.stringValue.hasSuffix("…"))
    v.keyDown(with: Keys.letter("a"))
    #expect(v.accessibilityValue() as? String == "x\u{3B1}")
    #expect(v.state.currentSlot.resolved().last?.style == .lcGreek)
    #expect(!c.statusLabel.stringValue.hasSuffix("…"))
    // Cmd+C is not a shortcut: it goes on to the Edit menu.
    #expect(!v.performKeyEquivalent(with: Keys.letter("c", .command)))
    // Plain letters still go through text input.
    v.keyDown(with: Keys.letter("b"))
    #expect(v.accessibilityValue() as? String == "x\u{3B1}b")
    // Cmd+I inserts an integral with limits at the script positions; the caret goes to the operand.
    #expect(v.performKeyEquivalent(with: Keys.letter("i", .command)))
    #expect(v.state.equation.root.items.last?.template?.kind == .bigOperator(.integral, .subSup))
    v.keyDown(with: Keys.letter("x"))
    #expect(v.accessibilityValue() as? String == "x\u{3B1}b∫_()^()(x)")
}
