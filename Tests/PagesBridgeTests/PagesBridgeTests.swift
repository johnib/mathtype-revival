import AppKit
import Carbon.HIToolbox
import Testing
@testable import PagesBridge
import EditorUI
import MathCore
import MathExport

@Test func gateRegistersOnlyForPages() {
    let ids: Set = [Pages.bundleID]
    #expect(AppGatedHotKey.shouldRegister(frontmost: "com.apple.Pages", bundleIDs: ids))
    #expect(!AppGatedHotKey.shouldRegister(frontmost: "com.apple.TextEdit", bundleIDs: ids))
    #expect(!AppGatedHotKey.shouldRegister(frontmost: "com.example.mathtyperevival", bundleIDs: ids))
    #expect(!AppGatedHotKey.shouldRegister(frontmost: nil, bundleIDs: ids))
}

@MainActor
@Test func gateFollowsFrontmostApp() {
    let key = HotKey(keyCode: UInt32(kVK_ANSI_E), modifiers: UInt32(cmdKey | optionKey | controlKey)) {}
    let gate = AppGatedHotKey(hotKey: key, bundleIDs: [Pages.bundleID])
    gate.update(frontmost: Pages.bundleID)
    #expect(key.isRegistered)
    gate.update(frontmost: "com.apple.TextEdit")
    #expect(!key.isRegistered)
    gate.update(frontmost: Pages.bundleID)
    #expect(key.isRegistered)
    gate.stop()
    #expect(!key.isRegistered)
}

@Test func pagesBundleIDMatchesInstalledApp() throws {
    let url = URL(fileURLWithPath: "/Applications/Pages Creator Studio.app")
    guard let bundle = Bundle(url: url) else { return } // Pages not installed here.
    #expect(bundle.bundleIdentifier == Pages.bundleID)
}

@Test func baselineFieldText() {
    #expect(BaselineShifter.fieldText(points: -3) == "-3 pt")
    #expect(BaselineShifter.fieldText(points: -2.66) == "-2.7 pt")
    #expect(BaselineShifter.fieldText(points: 0) == "0 pt")
    #expect(BaselineShifter.parse("\u{2212}3 pt") == -3)
    #expect(BaselineShifter.parse("-2.7 pt") == -2.7)
    #expect(BaselineShifter.parse("x") == nil)
}

@Test func testEquationHasBaselineAtDescent() throws {
    let pdf = try TestEquation.make()
    #expect(pdf.descent > 0)
    let doc = try #require(CGPDFDocument(CGDataProvider(data: pdf.data as CFData)!))
    let box = try #require(doc.page(at: 1)).getBoxRect(.mediaBox)
    #expect(box.size == pdf.size)
    #expect(PDFReader.read(pdf.data)?.equation == TestEquation.equation)
}

@Test func singleInstanceFindsAnotherCopyByBundleID() {
    let id = "com.example.mathtyperevival"
    let running: [(pid: pid_t, bundleID: String?)] = [(1, "com.apple.Pages"), (5, id), (9, id), (12, nil)]
    #expect(SingleInstance.other(myPID: 5, myBundleID: id, running: running) == 9)
    #expect(SingleInstance.other(myPID: 5, myBundleID: id, running: [(5, id), (1, "com.apple.Pages")]) == nil)
    #expect(SingleInstance.other(myPID: 5, myBundleID: nil, running: running) == nil)
}

@Test func documentNameDropsTheEditedSuffix() {
    #expect(DocumentName.clean("Thesis — Edited") == "Thesis")
    #expect(DocumentName.clean("Report.pages") == "Report.pages")
    #expect(DocumentName.clean("A - B") == "A - B")
    #expect(DocumentName.clean("  ") == nil)
}
