// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathExport
import MathLayout
@testable import EditorUI

// #429: Style > Define with "Use for new equations" off is the equation's own: it goes into
// the picture's payload and comes back when the equation is opened again.

private final class LoadHost: EquationHost {
    let equation: Equation?
    init(_ equation: Equation?) { self.equation = equation }
    var returnTitle: String { "Close and Return to Test" }
    let copyPasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    func load() -> Equation? { equation }
    func commit(_ pdf: EquationPDF) async throws {}
    func removeEquation() async throws {}
    func willCommit(closing: Bool) {}
    var documentName: String? { nil }
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func equationOnlyStylesGoIntoThePayloadAndComeBack() throws {
    let settings = EditorSettings(defaults: testDefaults("styles429"))
    let first = EditorWindowController(host: LoadHost(nil), settings: settings)
    first.equationView.insertText("ab", replacementRange: NSRange(location: NSNotFound, length: 0))
    var own = settings.styles
    own[.text]?.italic = true
    own[.function]?.bold = true
    settings.setStyles(own, forNewEquations: false)
    guard case .made(let pdf) = first.currentPicture() else { Issue.record("no picture"); return }
    let saved = try #require(PDFReader.read(pdf.data)?.equation)
    #expect(saved.styles?["text"]?.italic == true)
    #expect(saved.styles?["function"]?.bold == true)

    // Opened again: the equation's styles, not the ones for new equations.
    _ = EditorWindowController(host: LoadHost(saved), settings: settings)
    #expect(settings.styles[.text]?.italic == true)
    #expect(settings.styles[.function]?.bold == true)

    // A new equation starts from the styles for new equations.
    _ = EditorWindowController(host: LoadHost(nil), settings: settings)
    #expect(settings.styles[.text]?.italic == false)
}

/// #498: an equation keeps the look it was made with. The preferences for new equations change after it;
/// opened and closed with no change, its picture and its data stay the same.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func anOldEquationKeepsItsLookAfterThePreferencesChange() throws {
    let settings = EditorSettings(defaults: testDefaults("look498"))
    func picture(_ equation: Equation?, typing text: String = "") throws -> EquationPDF {
        let c = EditorWindowController(host: LoadHost(equation), settings: settings)
        c.equationView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        guard case .made(let pdf) = c.currentPicture() else { throw CocoaError(.featureUnsupported) }
        return pdf
    }
    let made = try picture(nil, typing: "x=ab")
    let old = try #require(PDFReader.read(made.data)?.equation)
    // Define Sizes, Define Styles and Define Spacing with "Use for new equations" on.
    settings.reloadSaved()
    var sizes = settings.sizes
    sizes.fullPoints = 24
    settings.setSizes(sizes)
    var styles = settings.styles
    styles[.variable] = StyleFont("Courier", bold: true)
    settings.setStyles(styles)
    var spacing = settings.spacing
    spacing[.operatorSpacing] = 300
    settings.setSpacing(spacing)

    let again = try picture(old)
    #expect(again.size == made.size)
    #expect(PDFReader.read(again.data)?.equation == old)
    // It is still not the preference: a new equation has the new look, and so has the equation when the user asks for it.
    #expect(try picture(nil, typing: "x=ab").size.height > made.size.height * 1.5)
    let c = EditorWindowController(host: LoadHost(old), settings: settings)
    c.loadPreferencesForNewEquations(nil)
    #expect(settings.sizes.fullPoints == 24 && settings.styles[.variable]?.family == "Courier")
}

/// An equation from a version that did not keep them opens with the preferences for new equations.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func anEquationWithoutDefinitionsOpensWithThePreferencesForNewEquations() throws {
    let settings = EditorSettings(defaults: testDefaults("look498b"))
    var sizes = settings.sizes
    sizes.fullPoints = 24
    settings.setSizes(sizes)
    let json = #"{"formatVersion":6,"root":{"size":"full","items":[{"char":{"ch":"x"}}]}}"#
    let c = EditorWindowController(host: LoadHost(try EquationCodec.decode(Data(json.utf8))), settings: settings)
    #expect(settings.sizes.fullPoints == 24)
    guard case .made(let pdf) = c.currentPicture() else { Issue.record("no picture"); return }
    #expect(PDFReader.read(pdf.data)?.equation.sizes?.full == 24, "from now on it keeps them")
}

/// The data stays readable for 0.2.0 and 0.2.1: the version and the three tables that they know, complete.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theLookIsWrittenInTheFormatOfVersion6() throws {
    let settings = EditorSettings(defaults: testDefaults("look498c"))
    let c = EditorWindowController(host: LoadHost(nil), settings: settings)
    let eq = c.withDefinitions(Equation(root: Slot(text: "x")))
    #expect(eq.formatVersion == 6)
    #expect(eq.styles?.count == EditorSettings.factoryStyles.count)
    #expect(eq.sizes?.isValid == true && eq.sizes?.percent.count == EditorSettings.factorySizes.percent.count)
    #expect(eq.spacing?.count == SpacingDimension.allCases.count)
    #expect(try EquationCodec.encode(eq).count < EquationCodec.Limits.maxDefinitionBytes)
}

/// #436: Size > Define and Define Spacing with "Use for new equations" off are the equation's own
/// too: in the payload, and back when it is opened again.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func equationOnlySizesAndSpacingGoIntoThePayloadAndComeBack() throws {
    let settings = EditorSettings(defaults: testDefaults("sizes436"))
    let first = EditorWindowController(host: LoadHost(nil), settings: settings)
    first.equationView.insertText("ab", replacementRange: NSRange(location: NSNotFound, length: 0))
    var sizes = settings.sizes
    sizes.percent[.symbol] = 250
    sizes.fullPoints = 14
    settings.setSizes(sizes, forNewEquations: false)
    var spacing = settings.spacing
    spacing[.lineSpacing] = 200
    settings.setSpacing(spacing, forNewEquations: false)
    guard case .made(let pdf) = first.currentPicture() else { Issue.record("no picture"); return }
    let saved = try #require(PDFReader.read(pdf.data)?.equation)

    _ = EditorWindowController(host: LoadHost(saved), settings: settings)
    #expect(settings.sizes.percent[.symbol] == 250 && settings.sizes.fullPoints == 14)
    #expect(settings.spacing[.lineSpacing] == 200)

    _ = EditorWindowController(host: LoadHost(nil), settings: settings)
    #expect(settings.sizes == EditorSettings.factorySizes)
    #expect(settings.spacing[.lineSpacing] == SpacingDimension.lineSpacing.factoryValue)
}

/// #437: Edit > Copy and Cut in the editor put the same own styles, sizes and spacing into the
/// copied picture as Close and Return does.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func copiedPictureCarriesTheEquationsOwnDefinitions() throws {
    let settings = EditorSettings(defaults: testDefaults("copy437"))
    let host = LoadHost(nil)
    let c = EditorWindowController(host: host, settings: settings)
    c.equationView.insertText("ab", replacementRange: NSRange(location: NSNotFound, length: 0))
    var own = settings.styles
    own[.text]?.italic = true
    settings.setStyles(own, forNewEquations: false)
    var sizes = settings.sizes
    sizes.percent[.symbol] = 250
    settings.setSizes(sizes, forNewEquations: false)
    func copied() throws -> Equation {
        let data = try #require(host.copyPasteboard.data(forType: .pdf))
        return try #require(PDFReader.read(data)?.equation)
    }
    c.equationView.copy(nil)
    #expect(try copied().styles?["text"]?.italic == true)
    #expect(try copied().sizes?.percent["symbol"] == 250)
    c.equationView.perform(EditCommand.selectLeft)
    c.equationView.cut(nil)
    #expect(try copied().styles?["text"]?.italic == true)
    #expect(try copied().root.linearText == "b")
}

// #515: Edit > Paste.

/// Into an empty editor: the same equation, with its look and its Inline Equation setting.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func pasteIntoAnEmptyEditorKeepsTheLookOfTheEquation() throws {
    let settings = EditorSettings(defaults: testDefaults("paste515"))
    func copy() throws -> (EquationPDF, NSPasteboard) {
        let host = LoadHost(nil)
        let c = EditorWindowController(host: host, settings: settings)
        c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        c.equationView.perform(EditCommand.setInline(false))
        var sizes = settings.sizes
        sizes.fullPoints = 24
        settings.setSizes(sizes, forNewEquations: false)
        c.equationView.copy(nil)
        guard case .made(let pdf) = c.currentPicture() else { throw CocoaError(.featureUnsupported) }
        return (pdf, host.copyPasteboard)
    }
    let (copied, pasteboard) = try copy()
    let empty = EditorWindowController(host: LoadHost(nil), settings: settings)
    #expect(settings.sizes.fullPoints == 12)
    empty.equationView.pasteboard = pasteboard
    empty.equationView.paste(nil)
    guard case .made(let pasted) = empty.currentPicture() else { Issue.record("no picture"); return }
    #expect(PDFReader.read(pasted.data)?.equation == PDFReader.read(copied.data)?.equation)
    #expect(pasted.size == copied.size)
    #expect(settings.sizesAreForThisEquationOnly, "new equations keep their sizes")
    empty.equationView.undo(nil)
    #expect(empty.equationView.state.equation.root.items.isEmpty, "one undo step")

    // Into an equation: the characters, in the look of that equation.
    let other = EditorWindowController(host: LoadHost(nil), settings: settings)
    other.equationView.insertText("a", replacementRange: NSRange(location: NSNotFound, length: 0))
    other.equationView.pasteboard = pasteboard
    other.equationView.paste(nil)
    #expect(other.equationView.state.equation.linearText == "ax" && other.equationView.state.equation.isInline)
    #expect(settings.sizes.fullPoints == 12)
}

private extension EditorSettings {
    var sizesAreForThisEquationOnly: Bool {
        sizes.fullPoints == 24 && EditorSettings(defaults: defaults).sizes.fullPoints == 12
    }
}

/// An equation of a newer app version: a message, not its data as characters.
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: ["text", "comment", "pdf", "pages"])
func pasteOfAnEquationThatCannotBeReadSaysSo(_ form: String) throws {
    let c = EditorWindowController(host: LoadHost(nil), settings: EditorSettings(defaults: testDefaults("newer515")))
    let v = c.equationView, pb = NSPasteboard(name: .init("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    v.pasteboard = pb
    let newer = Equation(root: Slot(text: "x"), formatVersion: Equation.currentFormatVersion + 1)
    pb.clearContents()
    switch form {
    case "text": pb.setString(try Payload.encode(newer), forType: .string)
    case "comment": pb.setString("x+1\n% \(try Payload.encodeForText(newer))", forType: .string)
    case "pdf": pb.setData(try PDFWriter.make(newer).data, forType: .pdf)
    default:
        pb.setString("\u{FFFC}", forType: .string)
        pb.setData(try PDFWriter.make(newer).data, forType: .init(PagesSelection.objectTypePrefix + "0123"))
    }
    v.paste(nil)
    #expect(v.state.equation.root.items.isEmpty)
    #expect(c.statusLabel.stringValue.contains("newer version"))
    pb.clearContents()
    pb.setString("a", forType: .string)
    v.paste(nil)
    #expect(v.state.equation.linearText == "a" && !c.statusLabel.stringValue.contains("newer"))
}

/// #525: one Undo takes back all of a paste into an empty editor, its look too, and Redo brings both back.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func undoOfAPasteIntoAnEmptyEditorTakesTheLookBack() throws {
    let settings = EditorSettings(defaults: testDefaults("undo525"))
    let host = LoadHost(nil)
    defer { host.copyPasteboard.releaseGlobally() }
    let c = EditorWindowController(host: host, settings: settings)
    let v = c.equationView
    func type(_ s: String) { v.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
    func setFull(_ points: Double) {
        var sizes = settings.sizes
        sizes.fullPoints = points
        settings.setSizes(sizes, forNewEquations: false)
    }
    setFull(24)
    EquationClipboard.write(try PDFWriter.make(c.withDefinitions(Equation(root: Slot(text: "x")))), to: host.copyPasteboard)
    // This equation has a look of its own, and an edit before the paste.
    setFull(14)
    type("a")
    v.selectAll(nil)
    v.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
    v.paste(nil)
    type("y")
    #expect(settings.sizes.fullPoints == 24 && v.state.equation.linearText == "xy")
    v.undo(nil)
    #expect(settings.sizes.fullPoints == 24, "the typing after it is not the paste")
    v.undo(nil)
    #expect(settings.sizes.fullPoints == 14 && v.layoutEngine.sizes.fullPoints == 14 && v.state.equation.root.items.isEmpty)
    v.undo(nil)
    #expect(settings.sizes.fullPoints == 14 && v.state.equation.linearText == "a")
    v.redo(nil)
    v.redo(nil)
    #expect(settings.sizes.fullPoints == 24 && v.state.equation.linearText == "x")
    // A look that the user changed after the paste is a step of its own (#637).
    setFull(30)
    var seen: [Double] = []
    for step in [v.undo, v.undo, v.redo, v.redo] { step(nil); seen.append(settings.sizes.fullPoints) }
    #expect(seen == [24, 14, 24, 30] && v.state.equation.linearText == "x")
    // Other text in place of the paste: its undo has nothing to do with the look.
    v.undo(nil)
    v.undo(nil)
    setFull(18)
    type("b")
    v.undo(nil)
    #expect(settings.sizes.fullPoints == 18 && v.state.equation.root.items.isEmpty)
    #expect(EditorSettings(defaults: settings.defaults).sizes.fullPoints == 12, "new equations keep their sizes")
}

/// #516: `mtr render` draws an equation as the editor does, from the tables in its payload.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theLayoutOfThePayloadIsTheLayoutOfTheEditor() throws {
    let settings = EditorSettings(defaults: testDefaults("mtr"))
    let x = Slot(text: "x"), plus = Slot(text: "sinx+1")
    var e = Equation(root: Slot(items: Slot(text: "f").items + [
        .template(Template(.fraction, [plus, x])), .template(Template(.superscript, [Slot(text: "\u{3B1}2")])),
        .template(Template(.squareRoot, [x])), .template(Template(.parentheses, [plus])), .char(Char("v", style: .vectorMatrix)),
    ]))
    func check(_ what: String) throws -> CGSize {
        e.styles = settings.equationStyles
        e.sizes = settings.equationSizes
        e.spacing = settings.equationSpacing
        let editor = settings.layout.layout(e.root), own = LinearLayout(of: e).layout(e.root)
        #expect(editor.inkBounds == own.inkBounds && editor.width == own.width && editor.caretX == own.caretX, "\(what)")
        return editor.inkBounds.size
    }
    let factory = try check("factory")
    settings.setStyles([.variable: StyleFont("Courier", italic: true), .number: StyleFont("Helvetica", bold: true)])
    settings.setSizes(SizeTable(fullPoints: 20, percent: SizeTable.defaultPercent.merging([.sub: 80]) { $1 }, increment: 2))
    settings.setSpacing([.fractionBarOverhang: 40, .superscriptHeight: 90, .horizontalFenceGap: 50, .characterWidth: 5, .primeHeight: 60])
    #expect(try check("changed") != factory)
}
