// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import Testing
@testable import EditorUI

/// Text that comes in through a paste and through the text system of macOS.
@MainActor
@Suite(.noVisibleWindows, .ownDefaults) struct TextInputTests {
    private let nowhere = NSRange(location: NSNotFound, length: 0)

    private func scalars(_ e: EditorDriver) -> [Unicode.Scalar] { e.state.equation.root.items.compactMap { $0.char?.scalar } }

    // MARK: A letter with a separate accent (#568)

    @Test func aPasteMakesOneCharacterOfALetterAndItsAccent() {
        let e = EditorDriver()
        e.paste("cafe\u{301}")
        #expect(scalars(e) == ["c", "a", "f", "\u{E9}"])
        let d = EditorDriver()
        d.view.workspacePreferences.allowTeXEntry = true
        d.paste("\\text{cafe\u{301}}")
        #expect(scalars(d) == ["c", "a", "f", "\u{E9}"])
    }

    @Test func insertedTextMakesOneCharacterOfALetterAndItsAccent() {
        let e = EditorDriver()
        e.view.insertText("n\u{303}o", replacementRange: nowhere)
        #expect(scalars(e) == ["\u{F1}", "o"])
    }

    /// Signs whose canonical form is another sign, or two, and marks with no composed letter, stay as they are.
    @Test(arguments: ["\u{2126}\u{212B}\u{2329}\u{2ADC}", "x\u{304}y", "\u{5E9}\u{5C1}\u{5B8}", "=\u{200B}a"]) func otherTextDoesNotChange(_ text: String) {
        #expect(Array(text.withComposedAccents.unicodeScalars) == Array(text.unicodeScalars))
    }

    // MARK: Text in place of a range (#569): the calls of the accent popup, when the user holds a key

    /// A click on é in the popup: one call, with the range of the e.
    @Test func theAccentPopupReplacesTheLetter() {
        let e = EditorDriver(Equation(root: Slot(items: [.template(Template(.fraction, [Slot(text: "x"), Slot()])), .char(Char("\u{1D4B3}"))])))
        e.type("ae")
        let caret = e.view.selectedRange()
        #expect(caret == NSRange(location: 5, length: 0), "a template is 1 unit, the script letter 2")
        let letter = NSRange(location: caret.location - 1, length: 1)
        #expect(e.view.attributedSubstring(forProposedRange: letter, actualRange: nil)?.string == "e")
        e.view.insertText("\u{E9}", replacementRange: letter)
        e.type("b")
        #expect(e.text == "(x)/()\u{1D4B3}a\u{E9}b")
        e.view.undo(nil)
        #expect(e.text == "(x)/()\u{1D4B3}ae")
    }

    /// VoiceOver has its own positions, in the words. It gets the new letter as one edit.
    @Test func voiceOverReadsTheNewLetter() {
        let e = EditorDriver()
        e.type("x"); e.cmd("f"); e.type("e")
        var posted: [NSAccessibility.Notification] = []
        let saved = EquationView.postAccessibility, view = e.view
        defer { EquationView.postAccessibility = saved }
        EquationView.postAccessibility = { v, n in if v === view { posted.append(n) } }
        e.view.insertText("\u{E9}", replacementRange: NSRange(location: 0, length: 1))
        #expect(posted == [.valueChanged, .selectedTextChanged])
        #expect(e.view.accessibilityValue() as? String == "x fraction, \u{E9} over empty")
        #expect(e.view.accessibilitySelectedTextRange() == NSRange(location: 13, length: 0))
        #expect(e.view.selectedRange() == NSRange(location: 1, length: 0))
    }

    /// With the arrow keys: the range comes with marked text, and the last call has none.
    @Test func theAccentPopupWithTheArrowKeys() {
        let e = EditorDriver()
        e.type("ae")
        let letter = NSRange(location: 1, length: 1), first = NSRange(location: 0, length: 1)
        e.view.setMarkedText("\u{E8}", selectedRange: first, replacementRange: letter)
        e.view.setMarkedText("\u{E9}", selectedRange: first, replacementRange: nowhere)
        e.view.insertText("\u{E9}", replacementRange: nowhere)
        #expect(e.text == "a\u{E9}")
        // Esc, and then other work: the range is over.
        e.view.setMarkedText("\u{E0}", selectedRange: first, replacementRange: first)
        e.view.unmarkText()
        e.view.insertText("b", replacementRange: nowhere)
        e.view.setMarkedText("\u{E0}", selectedRange: first, replacementRange: first)
        e.press(.left)
        e.view.insertText("c", replacementRange: nowhere)
        #expect(e.text == "a\u{E9}cb")
    }

    /// The new letter has the style of the one that it replaces, in a slot of a template too.
    @Test func theNewLetterKeepsTheStyle() {
        let e = EditorDriver()
        e.cmd("f")
        e.view.applyStyle(.style(.text))
        e.type("xe")
        e.view.insertText("\u{E9}", replacementRange: NSRange(location: 1, length: 1))
        let slot = e.state.equation.root.items[0].template!.slots[0]
        #expect(slot.items == [.char(Char("x", style: .text)), .char(Char("\u{E9}", style: .text))])
        #expect(e.state.cursor == EditorDriver.at(2, (0, 0)))
    }

    @Test func aRangeInTheTeXEntry() {
        let e = EditorDriver()
        e.view.workspacePreferences.allowTeXEntry = true
        for c in ["\\", "t", "e", "x", "t", "{", "e"] { e.view.insertText(c, replacementRange: nowhere) }
        #expect(e.view.selectedRange() == NSRange(location: 7, length: 0))
        e.view.insertText("\u{E9}", replacementRange: NSRange(location: 6, length: 1))
        #expect(e.view.texEntry == "\\text{\u{E9}")
        e.view.insertText("}", replacementRange: NSRange(location: 1, length: Int.max))
        #expect(e.view.texEntry == "\\text{\u{E9}}")
    }

    /// An input method for Japanese and a dead key: marked text with no range, then the text.
    @Test func inputMethodsInsertAtTheInsertionPoint() {
        let e = EditorDriver(Equation(root: Slot(text: "ab")))
        e.press(.left)
        e.view.setMarkedText("\u{B4}", selectedRange: NSRange(location: 1, length: 0), replacementRange: nowhere)
        #expect(!e.view.hasMarkedText() && e.view.markedRange() == nowhere && e.text == "ab")
        e.view.insertText("\u{E9}", replacementRange: nowhere)
        e.view.setMarkedText("\u{306B}\u{307B}", selectedRange: NSRange(location: 2, length: 0), replacementRange: nowhere)
        e.view.insertText("\u{65E5}\u{672C}", replacementRange: nowhere)
        #expect(e.text == "a\u{E9}\u{65E5}\u{672C}b")
        // Over a selection.
        e.press(.left, .left, modifiers: .shift)
        #expect(e.view.selectedRange() == NSRange(location: 2, length: 2))
        e.view.insertText("c", replacementRange: nowhere)
        #expect(e.text == "a\u{E9}cb")
    }

    @Test func aRangeThatIsNotInTheTextIsNotUsed() {
        let e = EditorDriver(Equation(root: Slot(text: "ab")))
        #expect(e.view.attributedSubstring(forProposedRange: NSRange(location: 3, length: 1), actualRange: nil) == nil)
        for range in [NSRange(location: 1, length: 5), NSRange(location: 9, length: 1), NSRange(location: 1, length: Int.max)] {
            e.view.insertText("c", replacementRange: range)
        }
        #expect(e.text == "abccc")
        e.view.insertText("", replacementRange: NSRange(location: 1, length: 4))
        #expect(e.text == "a")
        var actual = NSRange()
        #expect(e.view.attributedSubstring(forProposedRange: NSRange(location: 0, length: 9), actualRange: &actual)?.string == "a")
        #expect(actual == NSRange(location: 0, length: 1))
    }
}
