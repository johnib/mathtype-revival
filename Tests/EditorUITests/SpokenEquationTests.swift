// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
@testable import EditorUI

// #570: what VoiceOver gets of the equation: words, the insertion point and the selection.

private func chars(_ text: String, _ style: Style? = nil) -> [Item] { text.unicodeScalars.map { .char(Char($0, style: style)) } }
private func t(_ kind: TemplateKind, _ slots: Slot...) -> Item { .template(Template(kind, slots)) }
private func eq(_ items: [Item]...) -> Equation { Equation(root: Slot(items: items.flatMap { $0 })) }

@MainActor
@Test func anEquationReadsAsWords() {
    let x = chars("x"), a = Slot(text: "a"), b = Slot(text: "b"), sum = Slot(text: "a+b")
    let expected: [(Equation, String)] = [
        (Equation(), ""),
        (eq(x, [t(.superscript, Slot(text: "2"))]), "x to the power of 2"),
        (eq([t(.fraction, a, b)]), "fraction, a over b"),
        // The end of a part is clear.
        (eq([t(.fraction, sum, b)], chars("+1")), "fraction, a plus b over b, end fraction, plus 1"),
        (eq(x, [t(.superscript, sum)], chars("+1")), "x to the power of a plus b, end power, plus 1"),
        (eq(x, [t(.superscript, Slot(text: "-1"))]), "x to the power of minus 1"),
        (eq([t(.squareRoot, Slot(items: [t(.fraction, a, b)]))]), "square root of fraction, a over b, end root"),
        (eq([t(.nthRoot, Slot(text: "x"), Slot(text: "3"))]), "root with index 3, of x"),
        (eq(x, [t(.subSuperscript, Slot(text: "i"), Slot(text: "2"))]), "x sub i, to the power of 2"),
        (eq(x, [t(.superscript, Slot(text: "*"))]), "x superscript asterisk"),
        (eq([t(.leftSuperscript, Slot(text: "14"))], chars("C")), "left superscript 14, capital C"),
        (eq([t(.parentheses, sum), t(.superscript, Slot(text: "2"))]),
         "open parenthesis a plus b close parenthesis to the power of 2"),
        (eq([t(.fence(open: "{", close: nil), a)]), "open brace a"),
        (eq([t(.absoluteValue, Slot(text: "x"))]), "absolute value of x"),
        (eq([t(.absoluteValue, Slot(items: [t(.matrix(rows: 1, columns: 1), a)]))]),
         "determinant of 1 by 1 matrix, row 1, a, end matrix, end determinant"),
        (eq([t(.bigOperator(.sum, .underOver), Slot(text: "i"), Slot(text: "i=1"), Slot(text: "n"))]),
         "sum from i equals 1 to n of i"),
        (eq([t(.bigOperator(.contourIntegral, .sub), Slot(text: "f"), Slot(text: "C"))]), "contour integral over capital C of f"),
        (eq([t(.limit(.under), Slot(text: "lim"), Slot(text: "n\u{2192}\u{221E}"))], x), "lim with n right arrow infinity below, x"),
        (eq([t(.matrix(rows: 2, columns: 2), a, b, Slot(text: "c"), Slot())]), "2 by 2 matrix, row 1, a, b, row 2, c, empty, end matrix"),
        (eq([t(.pile, a, b)]), "2 lines, line 1, a, line 2, b, end lines"),
        (eq([t(.labeledArrow(.largeOverSmall, .upper), Slot(text: "x"))]), "large over small arrows with upper label x"),
        (eq([t(.accent(.hat), a), t(.bar(.over), sum)]), "a with hat, over-bar, a plus b, end over-bar"),
        // Characters.
        (eq(chars("2sinx+3.5y=\u{3B1}\u{3A9}")), "2 sin x plus 3.5 y equals alpha capital omega"),
        (eq(chars("a\u{2264}b\u{2006}c")), "a less than or equal to b thin space c"),
        (eq(chars("if x > 0 ", .text), x), "if x > 0 x"),
        (eq(chars("v", .vectorMatrix)), "bold v"),
        (eq(chars("f'x")), "f prime x"), // from before #602
        (eq([.char(Char("f", embellishments: [.prime])), .char(Char("=", embellishments: [.not])),
             .char(Char("v", embellishments: [.rightArrow]))]), "f prime not equals v with right arrow"),
    ]
    for (equation, words) in expected { #expect(SpokenEquation(equation).text == words) }
}

/// The value had code names such as `largeOverSmall^(x)`.
@MainActor
@Test func eachTemplateReadsAsWordsWithNoCodeNames() {
    for kind in TemplateKind.allCases {
        for slot in [Slot(text: "x"), Slot(text: "a+b"), Slot()] {
            let words = SpokenEquation(eq([.template(Template(kind, Array(repeating: slot, count: kind.slotCount)))])).text
            #expect(words.wholeMatch(of: /[a-zX0-9, -]+/) != nil && !words.contains("  "), "\(kind): \(words)")
        }
    }
    for mark in Embellishment.allCases {
        let words = SpokenEquation(eq([.char(Char("x", embellishments: [mark]))])).text
        #expect(words.wholeMatch(of: /[a-z -]+/) != nil && words != "x", "\(mark): \(words)")
    }
}

/// Each insertion point has a place in the words, and the words lead back to it.
@MainActor
@Test func eachInsertionPointHasAPlaceInTheWords() {
    for kind in TemplateKind.allCases {
        let equation = eq(chars("y"), [.template(Template(kind, Array(repeating: Slot(text: "12z"), count: kind.slotCount)))], chars("w"))
        let words = SpokenEquation(equation)
        #expect(words.length == words.text.utf16.count)
        for path in equation.slotPaths {
            let count = equation.slot(at: path)!.items.count
            let places = (0...count).map { words.offset(of: Cursor(path: path, index: $0)) }
            #expect(places == places.sorted() && Set(places).count == places.count, "\(kind) \(path)")
            // A part with no word before it, such as the base of a limit, starts at the same place as its template.
            for place in places { #expect(words.offset(of: words.cursor(at: place)) == place, "\(kind) \(path)") }
            let first = words.range(of: 0..<1, in: path)
            #expect((words.text as NSString).substring(with: first) == (path.isRoot ? "y" : "1"), "\(kind) \(path)")
        }
    }
}

@MainActor
@Suite(.noVisibleWindows, .ownDefaults) struct EquationAccessibilityTests {
    private func editor(_ equation: Equation, _ name: String = #function) -> EditorWindowController {
        let c = EditorWindowController(settings: EditorSettings(defaults: testDefaults(name)))
        c.equationView.load(equation)
        c.window?.makeFirstResponder(c.equationView)
        return c
    }

    @Test func theEquationGivesItsTextInsertionPointAndSelection() {
        let c = editor(eq(chars("x+"), [t(.fraction, Slot(text: "a"), Slot(text: "b"))])), v = c.equationView
        #expect(v.accessibilityRole() == .textArea && v.accessibilityLabel() == "Equation")
        #expect(v.accessibilityValue() as? String == "x plus fraction, a over b")
        #expect(v.accessibilityNumberOfCharacters() == 25 && v.accessibilityInsertionPointLineNumber() == 0)
        #expect(v.accessibilitySelectedTextRange() == NSRange(location: 25, length: 0) && v.accessibilitySelectedText() == "")
        // What VoiceOver reads for each Right: the words between the two places.
        v.keyDown(with: Keys.event(code: 115, [], chars: "\u{F729}", ignoring: "\u{F729}", extraFlags: .function)) // Home
        var at = v.accessibilitySelectedTextRange().location, read: [String] = []
        #expect(at == 0)
        for _ in 0..<5 {
            v.keyDown(with: Keys.event(code: KeyCodes.rightArrow, [], chars: "\u{F703}", ignoring: "\u{F703}", extraFlags: [.function, .numericPad]))
            let next = v.accessibilitySelectedTextRange().location
            read.append(v.accessibilityString(for: NSRange(location: at, length: next - at)) ?? "")
            at = next
        }
        #expect(read == ["x ", "plus ", "fraction, ", "a", " over "])
        v.selectAll(nil)
        #expect(v.accessibilitySelectedText() == "x plus fraction, a over b")
        #expect(v.accessibilitySelectedTextRange() == NSRange(location: 0, length: 25))
        #expect(v.accessibilityString(for: NSRange(location: 20, length: 99)) == "ver b", "a range past the end is cut")
    }

    @Test func voiceOverMovesTheInsertionPoint() {
        let c = editor(eq(chars("x+"), [t(.fraction, Slot(text: "a"), Slot(text: "b"))])), v = c.equationView
        v.setAccessibilitySelectedTextRange(NSRange(location: 17, length: 0))
        #expect(v.state.cursor == Cursor(path: SlotPath([.init(item: 2, slot: 0)]), index: 0))
        v.insertText("c", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(v.accessibilityValue() as? String == "x plus fraction, c a over b, end fraction")
        v.setAccessibilitySelectedTextRange(NSRange(location: 0, length: 6))
        #expect(v.state.selection == 0..<2 && v.accessibilitySelectedText() == "x plus")
        // The frame of a part is on the part.
        let a = v.accessibilityFrame(for: NSRange(location: 0, length: 1)), b = v.accessibilityFrame(for: NSRange(location: 2, length: 4))
        #expect(a.width > 0 && a.height > 0 && a.minX < b.minX)
    }

    /// The function names of the equation, not a list of its own.
    @Test func theWordsFollowFunctionsRecognized() {
        let c = editor(eq(chars("erfx"))), v = c.equationView
        #expect(v.accessibilityValue() as? String == "e r f x")
        c.settings.setFunctionNames(["erf"])
        #expect(v.accessibilityValue() as? String == "erf x")
    }

    @Test func anEditAndAMoveArePosted() {
        let c = editor(Equation()), v = c.equationView
        var posted: [NSAccessibility.Notification] = []
        let saved = EquationView.postAccessibility
        defer { EquationView.postAccessibility = saved }
        EquationView.postAccessibility = { view, n in if view === v { posted.append(n) } }
        v.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(posted == [.valueChanged, .selectedTextChanged])
        posted = []
        v.perform(EditCommand.moveLeft)
        #expect(posted == [.selectedTextChanged])
        posted = []
        v.perform(EditCommand.selectRight)
        #expect(posted == [.selectedTextChanged])
        posted = []
        c.setZoom(4)
        #expect(posted.isEmpty, "nothing changed in the text")
    }
}
