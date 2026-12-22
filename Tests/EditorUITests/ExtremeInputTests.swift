// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathExport
@testable import EditorUI

// #510: extreme values from the user, a preferences file, the saved preferences or the clipboard.

@MainActor
@Suite(.noVisibleWindows, .ownDefaults) struct ExtremeInputTests {
    /// An earlier version saved what Define Sizes got. The editor and the dialog open with the factory values
    /// in place of those out of the limits, and keep the others.
    @Test func savedSizesOutOfTheLimitsAreNotTaken() {
        let d = testDefaults("saved")
        d.set(Data(#"{"full":1e20,"increment":1e300,"percent":{"sub":1e300,"user1":80}}"#.utf8), forKey: EditorSettings.sizesKey)
        d.set(Data(#"{"lineSpacing":1e300,"fractionGap":-1,"limitHeight":30}"#.utf8), forKey: EditorSettings.spacingKey)
        let s = EditorSettings(defaults: d)
        #expect(s.sizes.fullPoints == 12 && s.sizes.increment == 1 && s.sizes.percent[.sub] == 58 && s.sizes.percent[.user1] == 80)
        #expect(s.spacing[.lineSpacing] == 150 && s.spacing[.fractionGap] == 8 && s.spacing[.limitHeight] == 30)
        // What the editor writes, a reader takes.
        #expect(s.equationSizes.isValid)
        let sizes = DefineSizesDialog(settings: s)
        sizes.show(on: nil)
        #expect(sizes.fields[.full]?.stringValue == "12")
        sizes.pressCancel()
        let c = EditorWindowController(settings: s)
        c.equationView.perform(EditorCommand.squareRoot)
        #expect(c.statusText.contains("Full = 12"))
    }

    /// The whole way of a hostile payload: decode, open, change the size, make the picture.
    @Test func aPayloadWithHugeSizesOpens() throws {
        let json = #"{"formatVersion":6,"root":{"size":"full","items":[{"template":{"kind":"squareRoot","slots":[{"size":"full","items":[{"char":{"ch":"x","pointSize":1e300,"sizeSteps":9223372036854775807}}]}]}}]}}"#
        let v = EquationView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        v.load(try EquationCodec.decode(Data(json.utf8)))
        v.selectAll(nil)
        #expect(v.perform(EditorCommand.larger))
        #expect(try PDFWriter.make(v.state.equation, layout: v.layoutEngine).size.height < 40_000)
    }

    private func editor(_ pasteboard: NSPasteboard) -> EditorWindowController {
        let s = EditorSettings(defaults: testDefaults("tex"))
        var w = s.workspacePreferences
        w.allowTeXEntry = true
        s.setWorkspacePreferences(w)
        return EditorWindowController(host: StandaloneHost(pasteboard: pasteboard), settings: s)
    }

    /// TeX over a limit goes nowhere, and the status bar says why.
    @Test(arguments: ["{", "\\sqrt{"]) func teXThatIsTooDeepIsRefusedWithALine(_ level: String) {
        let pb = NSPasteboard(name: .init("MTRTests.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        let c = editor(pb), v = c.equationView
        // One level more than an equation takes, and more than the parser takes.
        for n in [level == "{" ? TeXReader.maxDepth + 1 : 33, 100_000] {
            let tex = String(repeating: level, count: n) + "x"
            pb.clearContents()
            pb.setString(tex, forType: .string)
            v.paste(nil)
            #expect(v.state.equation.root.items.isEmpty && v.pasteNote == .tooLarge)
            #expect(c.statusLabel.stringValue.hasPrefix("Not pasted: an equation takes 32 templates"))
            // The line goes with the next edit.
            v.insertText("y", replacementRange: NSRange(location: NSNotFound, length: 0))
            #expect(v.pasteNote == nil && c.statusLabel.stringValue.hasPrefix("Style:"))
            v.state = EditorState()
            // The same typed: the entry stays, for Return and for a command that reads the equation.
            v.texEntry = tex + (level == "\\sqrt{" ? String(repeating: "}", count: n) : "")
            v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            #expect(v.texEntry != nil && v.state.equation.root.items.isEmpty)
            #expect(v.texNote?.hasPrefix("The equation has no room for this TeX: it takes 32") == true)
            #expect(!v.completeTeXEntry() && v.texEntry != nil)
            v.texEntry = nil
        }
        // At the limit it goes in.
        v.texEntry = String(repeating: "\\sqrt{", count: 32) + "x"
        v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        #expect(v.state.equation.root.items.count == 1 && v.pasteNote == nil)
    }
}
