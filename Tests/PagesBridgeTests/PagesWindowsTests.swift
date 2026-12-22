// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
import EditorUI
import Foundation
import MathCore
import MathExport
import Testing
@testable import PagesBridge

// #480: which window of Pages takes the keys of a commit, what kind of dialog it is, and whether
// Pages has an insertion point at Cmd+E.

/// A window or a part of one, as Accessibility gives it.
private struct Element: WindowElement {
    var role = "AXWindow"
    var attributes: [String: String] = [:]
    var children: [Element] = []
    func string(_ attribute: String) -> String { attributes[attribute] ?? "" }

    static func window(_ subrole: String = kAXStandardWindowSubrole, title: String = "", id: String = "",
                       label: String = "", children: [Element] = []) -> Element {
        Element(attributes: [kAXSubroleAttribute: subrole, kAXTitleAttribute: title, kAXIdentifierAttribute: id,
                             kAXDescriptionAttribute: label], children: children)
    }
    static func sheet(title: String = "", id: String = "", label: String = "") -> Element {
        Element(role: "AXSheet", attributes: [kAXTitleAttribute: title, kAXIdentifierAttribute: id,
                                              kAXDescriptionAttribute: label])
    }
}

private func shows(focused: Element?, main: Element?) -> Bool? {
    PagesDialog.find(focused: focused, main: { main }).map { $0 != nil }
}

@Test func aSheetOrADialogWithTheKeyboardStopsTheInsert() {
    let document = Element.window(title: "Thesis")
    #expect(shows(focused: document, main: document) == false)
    // The question at the close of a document is the focused window itself (#180).
    #expect(shows(focused: .sheet(), main: document) == true)
    #expect(shows(focused: .window(title: "Thesis", children: [.sheet()]), main: document) == true)
    #expect(shows(focused: .window(kAXDialogSubrole), main: document) == true)
    #expect(shows(focused: .window(kAXSystemDialogSubrole), main: document) == true)
    // AppKit gives the Open and Save dialogs the subrole of a document window.
    #expect(shows(focused: .window(title: "Open", id: "open-panel"), main: document) == true)
    #expect(shows(focused: .window(title: "Save", id: "save-panel"), main: document) == true)
    // A panel such as Colors has the keyboard: the sheet of the document stops the insert.
    #expect(shows(focused: .window(kAXFloatingWindowSubrole), main: .window(children: [.sheet()])) == true)
    #expect(shows(focused: nil, main: .window(children: [.sheet()])) == true)
    #expect(shows(focused: nil, main: document) == false)
    #expect(shows(focused: nil, main: nil) == nil, "Pages does not answer")
}

/// The keys go to the document window with the keyboard. What another window shows does not count.
@Test func aSheetOfAnotherWindowDoesNotStopTheInsert() {
    #expect(shows(focused: .window(title: "Thesis"), main: .window(title: "Notes", children: [.sheet()])) == false)
    // The name of a document can be anything.
    #expect(shows(focused: .window(title: "Welcome to Pages"), main: nil) == false)
    // A tip is a popover, in the window or with the keyboard.
    let tip = Element(role: "AXPopover")
    #expect(shows(focused: .window(children: [tip]), main: .window(children: [tip])) == false)
    #expect(shows(focused: tip, main: .window(children: [tip])) == false)
}

@Test func theKindOfADialogComesFromAClosedList() {
    func kind(_ e: Element) -> PagesDialog { PagesDialog(of: e) }
    #expect(kind(.window(id: "open-panel", label: "alert")) == .openPanel)
    #expect(kind(.sheet(id: "save-panel")) == .savePanel)
    #expect(kind(.window(kAXDialogSubrole, title: "Choose a Template")) == .templateChooser)
    #expect(kind(.window(kAXDialogSubrole, title: "What\u{2019}s New in Pages")) == .welcome)
    #expect(kind(.window(kAXDialogSubrole, title: "Welcome to Pages")) == .welcome)
    #expect(kind(.sheet(label: "alert")) == .message)
    // Never a name of the user's.
    #expect(kind(.sheet(title: "Thesis", label: "Thesis")) == .other)
}

@MainActor
@Test func theAlertNamesTheDialog() {
    func info(_ error: PagesBridgeError, _ dialog: PagesDialog?) -> String {
        CommitAlert.make(for: error, editorOpen: true, dialog: dialog).info
    }
    for error in [PagesBridgeError.pagesShowsDialog, .pagesShowedDialogDuringInsert,
                  .stoppedAfterTheDelete(cause: .pagesShowsDialog)] {
        #expect(info(error, .templateChooser).contains("It is the template chooser."))
        #expect(info(error, .openPanel).contains("It is the Open dialog."))
        #expect(info(error, .savePanel).contains("It is the Save dialog."))
        #expect(info(error, .welcome).contains("It is the welcome window of Pages."))
        #expect(info(error, .message).contains("It is a message or a question from Pages. Read it there."))
        #expect(info(error, .other) == info(error, nil) && !info(error, nil).contains("It is"))
    }
    // Pages can ask about the document at its first change. "Cancel" there takes the change back.
    let taken = "Some answers take the equation out again."
    #expect(info(.pagesShowedDialogDuringInsert, .message).contains(taken))
    #expect(!info(.pagesShowsDialog, .message).contains(taken))
    // The dialog of an earlier commit says nothing about another error.
    #expect(info(.noTextCaret, .savePanel) == info(.noTextCaret, nil))
}

/// Pages without an insertion point: Insert > Line Break is off while Pages has the keyboard.
@Test func theInsertionPointCountsOnlyWhilePagesHasTheKeyboard() {
    func look(_ keyboard: [pid_t?], lineBreak: Bool?) -> Bool? {
        var keyboard = keyboard
        return InsertionPoint.look(pid: 7, keyboard: { keyboard.removeFirst() }, lineBreak: { lineBreak })
    }
    #expect(look([7, 7], lineBreak: true) == true)
    #expect(look([7, 7], lineBreak: false) == false)
    #expect(look([7, 7], lineBreak: nil) == nil, "Pages does not answer, or its menus are not in English")
    // In the background all menu items of Pages are off.
    #expect(look([7, 8], lineBreak: false) == nil, "the editor took the keyboard during the look")
    #expect(look([8], lineBreak: false) == nil)
    #expect(look([nil], lineBreak: false) == nil)
}

/// The look does not hold up the open: it runs off the main thread, and the answer comes later.
@MainActor
@Test func theLookAtTheInsertionPointIsOffTheMainThread() async {
    var opened = false
    let has = await withCheckedContinuation { (done: CheckedContinuation<(Bool?, Bool), Never>) in
        InsertionPoint.load(pid: 7, look: { _ in Thread.isMainThread ? true : false }) { done.resume(returning: ($0, opened)) }
        opened = true
    }
    #expect(has.0 == false, "read on the main thread")
    #expect(has.1, "the open waited for the answer")
}

@MainActor
@Test func onlyANewEquationNeedsAnInsertionPoint() {
    func needs(_ target: PagesHost.Target) -> Bool { InsertionPoint.isNeeded(by: PagesHost(app: .current, target: target)) }
    #expect(needs(.caret))
    #expect(!needs(.object) && !needs(.selection) && !needs(.lastInsert))
    #expect(!InsertionPoint.isNeeded(by: StandaloneHost()))
}
