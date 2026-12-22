// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathExport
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

/// Styles that are the ones for new equations are not written into the payload.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func stylesForNewEquationsAreNotWrittenIntoThePayload() throws {
    let settings = EditorSettings(defaults: testDefaults("styles429b"))
    let c = EditorWindowController(host: LoadHost(nil), settings: settings)
    c.equationView.insertText("ab", replacementRange: NSRange(location: NSNotFound, length: 0))
    var own = settings.styles
    own[.text]?.italic = true
    settings.setStyles(own, forNewEquations: true)
    guard case .made(let pdf) = c.currentPicture() else { Issue.record("no picture"); return }
    #expect(try #require(PDFReader.read(pdf.data)?.equation).styles == nil)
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
