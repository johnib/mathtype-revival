// SPDX-License-Identifier: LicenseRef-MITNC-1.0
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
    #expect(!AppGatedHotKey.shouldRegister(frontmost: "dev.barazany.mathtyperevival", bundleIDs: ids))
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
    let id = "dev.barazany.mathtyperevival"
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

/// #135/#136: Pages answers the window title read in 1.8-2.7 s right after it loses the
/// front. The read runs in the background: `load` returns at once (the editor opens without
/// waiting) and the name comes later, on the main thread.
@MainActor
@Test func documentNameIsReadWithoutBlockingTheMainThread() async {
    // A slow Pages: the read answers only after `load` has returned. A `load` that waited
    // for the read gets no name (the read gives up after 10 s). No wall-clock limit (#298).
    let pagesAnswers = DispatchSemaphore(value: 0)
    let name: String? = await withCheckedContinuation { done in
        DocumentName.load(pid: 1, read: { _ in
            pagesAnswers.wait(timeout: .now() + 10) == .success ? "Thesis" : nil
        }, done: { name in
            MainActor.assertIsolated()
            done.resume(returning: name)
        })
        pagesAnswers.signal() // `load` returned while the read still waits
    }
    #expect(name == "Thesis")
}

/// #138: the keyboard hold of a commit dropped Cmd+E as a shortcut, so a Cmd+E typed right
/// after Close and Return was lost. Our hot key passes the hold (the hot key handler waits
/// for the commit); other shortcuts are still held.
@Test func keyboardHoldLetsTheHotKeyThrough() throws {
    #expect(holdDecision(type: .keyDown, ours: false, hotKey: true) == .pass)
    #expect(holdDecision(type: .keyUp, ours: false, hotKey: true) == .pass)
    #expect(holdDecision(type: .flagsChanged, ours: false, hotKey: true) == .pass) // #198
    func key(_ code: Int, _ flags: CGEventFlags) throws -> CGEvent {
        let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                     virtualKey: CGKeyCode(code), keyDown: true))
        e.flags = flags
        return e
    }
    #expect(KeyboardHold.isHotKey(try key(kVK_ANSI_E, .maskCommand)))
    #expect(!KeyboardHold.isHotKey(try key(kVK_ANSI_E, [.maskCommand, .maskShift])))
    #expect(!KeyboardHold.isHotKey(try key(kVK_ANSI_E, [])))
    #expect(!KeyboardHold.isHotKey(try key(kVK_ANSI_Z, .maskCommand)))
}

/// #137: the commit and Baseline Shift logs give the time of each step.
@Test func stepTimesListEachStepAndTheTotal() {
    var t = StepTimes()
    t.mark("front")
    t.mark("select")
    #expect(t.steps.map(\.0) == ["front", "select"])
    let d = t.description
    #expect(d.hasPrefix("front "))
    #expect(d.contains(", select "))
    #expect(d.contains(", total "))
}

/// #144: while the fast-insert panel has the keyboard, Cmd+E is the editor's: the hot key is
/// not registered, even with Pages in front.
@Test func gateDoesNotRegisterWhileSuspended() {
    let ids: Set = [Pages.bundleID]
    #expect(AppGatedHotKey.shouldRegister(frontmost: Pages.bundleID, bundleIDs: ids))
    #expect(!AppGatedHotKey.shouldRegister(frontmost: Pages.bundleID, bundleIDs: ids, suspended: true))
}
