// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathLayout
@testable import EditorUI

// #523: the insertion point is where the next character goes in. In right-to-left text that depends on the
// character, so on the keyboard layout, as in the text system of macOS.

@MainActor
private func view(_ items: [Item], at index: Int? = nil) -> EquationView {
    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 600, height: 200))
    v.load(Equation(root: Slot(items: items)))
    v.state.setCursor(index: index ?? items.count)
    return v
}
private func text(_ s: String) -> [Item] { s.unicodeScalars.map { .char(Char($0, style: .text)) } }
private func math(_ s: String) -> [Item] { Slot(text: s).items }

/// The insertion point in layout points.
@MainActor private func x(_ v: EquationView) -> Double { Double((v.caretRect.minX - v.baselineOrigin.x) / v.zoom) }
/// From x to x of each item, from the highlight of a selection of it.
@MainActor private func item(_ v: EquationView, _ i: Int) -> ClosedRange<Double> { v.row.slots[0].pieces(of: i..<i + 1).first ?? 0...0 }
@MainActor private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= 0.51 } // the bar is on a whole pixel
@MainActor private func with(_ layout: String, _ body: () throws -> Void) throws {
    try KeyLayout.$testLayout.withValue(Layouts.named(layout)) { try body() }
}

@MainActor
@Suite(.noVisibleWindows) struct RightToLeftCaretTests {

    @Test func theInsertionPointAfterAHebrewWordFollowsTheKeyboard() throws {
        try with("Hebrew") {
            let v = view(math("x") + text("אבג"))
            #expect(near(x(v), item(v, 3).lowerBound), "at the left end: the next letter goes there")
            // Letter by letter: the insertion point stays at the left of the last one.
            for letter in ["ד", "ה"] {
                v.state.insert(text: letter)
                #expect(near(x(v), item(v, v.state.cursor.index - 1).lowerBound))
            }
            // The Math style: a letter in it is not a part of the text, so it goes to the right.
            v.state.applyStyle(.math)
            #expect(near(x(v), v.row.width))
        }
        try with("US") {
            let v = view(math("x") + text("אבג"))
            v.state.applyStyle(.math)
            #expect(near(x(v), v.row.width), "the next math goes to the right of the word")
        }
    }

    /// With each keyboard, at each gap: the new character appears at the insertion point.
    @Test(arguments: ["Hebrew", "US"], ["אבג", "אב ", " אב ", "אב 12", "אב 12 גד", "אב, גד.", "אב abc", "abc אב", "abc אב def", "שָׁלוֹם", "בّ"])
    func theNextCharacterGoesInAtTheInsertionPoint(layout: String, s: String) throws {
        try with(layout) {
            for items in [text(s), math("x") + text(s) + math("+y"), text(s) + [.template(Template(.squareRoot, [Slot(text: "2")]))]] {
                for gap in 0...items.count {
                    let v = view(items, at: gap)
                    let place = x(v), old = (0..<items.count).map { item(v, $0) }
                    v.state.insert(text: layout == "Hebrew" ? "ק" : "k")
                    let new = item(v, gap)
                    /// The items at the left of the new one are at the left of the insertion point.
                    for (i, before) in old.enumerated() where before.upperBound - before.lowerBound > 0.01 {
                        let now = item(v, i < gap ? i : i + 1)
                        guard now.upperBound <= new.lowerBound + 0.01 else { continue }
                        #expect(before.upperBound <= place + 0.51, "\(s) gap \(gap), item \(i)")
                    }
                }
            }
        }
    }

    private func press(_ v: EquationView, atX x: Double, _ type: NSEvent.EventType = .leftMouseDown, _ flags: NSEvent.ModifierFlags = []) {
        let p = v.viewRect(CGRect(x: x, y: 1, width: 0, height: 0)).origin
        let e = NSEvent.mouseEvent(with: type, location: v.convert(p, to: nil), modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                   context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        if type == .leftMouseDown { v.mouseDown(with: e) } else { v.mouseDragged(with: e) }
    }

    /// A click shows the insertion point where the user clicked, also at the ends of a word.
    @Test(arguments: ["Hebrew", "US"]) func aClickShowsTheInsertionPointThere(layout: String) throws {
        try with(layout) {
            for items in [text("אבגד"), math("x") + text("אבגד") + math("+y"), text("abc אב def")] {
                let v = view(items)
                for i in items.indices {
                    let letter = item(v, i)
                    for (at, end) in [(0.25, letter.lowerBound), (0.75, letter.upperBound)] {
                        press(v, atX: letter.lowerBound + at * (letter.upperBound - letter.lowerBound))
                        // At an end of the text where no next character can go: the gap next to the math.
                        let isEnd = v.row.slots[0].caretX.firstIndex { near($0, end) } == v.state.cursor.index
                        #expect(near(x(v), end) || isEnd, "\(layout), item \(i) at \(at): \(x(v)), not \(end)")
                    }
                }
            }
        }
    }

    /// The user goes on with a word: a click at its left end, and the next letter goes in there.
    @Test func aClickAtTheLeftEndOfAWordGoesOnWithIt() throws {
        try with("Hebrew") {
            let v = view(math("x") + text("אבגד") + math("+y"))
            press(v, atX: item(v, 4).lowerBound + 0.5)
            #expect(v.state.cursor.index == 5)
            press(v, atX: item(v, 4).lowerBound + 0.6, .leftMouseDragged) // the hand is not still
            #expect(v.state.cursor.index == 5 && v.state.selection == nil)
            press(v, atX: item(v, 0).upperBound - 0.5)
            #expect(v.state.cursor.index == 1, "at the other side of that place: after the x")
            press(v, atX: item(v, 4).lowerBound + 0.5)
            press(v, atX: item(v, 3).upperBound - 0.5, .leftMouseDragged)
            #expect(v.state.selection == 3..<5, "a drag from there: the letters under it")
            // Shift+click from the insertion point at the left end.
            press(v, atX: item(v, 4).lowerBound + 0.5)
            press(v, atX: item(v, 3).upperBound - 0.5, .leftMouseDown, .shift)
            #expect(v.state.selection == 3..<5)
        }
    }

    /// Another keyboard: the insertion point moves at once.
    @Test(.ownDefaults) func theInsertionPointFollowsAChangeOfTheKeyboard() throws {
        let c = EditorWindowController(settings: EditorSettings(defaults: testDefaults("caret-keyboard"))), v = c.equationView
        v.load(Equation(root: Slot(items: math("x") + text("אבג") + math("y"))))
        v.state.setCursor(index: 4)
        v.state.applyStyle(.math)
        try with("US") { #expect(near(x(v), item(v, 1).upperBound)) }
        v.state.applyStyle(.style(.text))
        try with("Hebrew") {
            NotificationCenter.default.post(name: NSTextInputContext.keyboardSelectionDidChangeNotification, object: nil)
            #expect(near(x(v), item(v, 3).lowerBound))
        }
    }

    /// With no right-to-left text the keyboard changes nothing.
    @Test func otherTextDoesNotDependOnTheKeyboard() throws {
        for layout in ["Hebrew", "US"] {
            try with(layout) {
                for gap in 0...6 {
                    let v = view(math("a+") + text("b, c"), at: gap)
                    #expect(near(x(v), v.row.caretX[gap]))
                }
            }
        }
    }

    @Test func theLayoutsThatGoFromRightToLeft() throws {
        for name in ["Hebrew", "Hebrew-PC", "Hebrew-QWERTY", "Arabic"] { #expect(try Layouts.named(name).typesFromRightToLeft, "\(name)") }
        for name in ["US", "Russian", "Greek", "German", "French", "Dvorak"] { #expect(try !Layouts.named(name).typesFromRightToLeft, "\(name)") }
    }
}
