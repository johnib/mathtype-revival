// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathExport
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

    // MARK: A letter with a mark that has no composed form (#585)

    /// x and U+0304, as statistics texts and web pages have it, is the x with an over-bar of the palette.
    @Test func aPastedMarkGoesOnItsLetter() {
        let e = EditorDriver()
        e.paste("x\u{304} = 3p\u{302}")
        #expect(e.state.equation.root.items == [.char(Char("x", embellishments: [.overBar])), .char(Char("=")), .char(Char("3")),
                                                .char(Char("p", embellishments: [.hat]))])
        #expect(LaTeXWriter.latex(e.state.equation) == "\\bar{x}=3\\hat{p}")
        #expect(MathMLWriter.row(e.state.equation.root) == "<mrow><mover accent=\"true\"><mi>x</mi><mo>\u{AF}</mo></mover><mo>=</mo>"
            + "<mn>3</mn><mover accent=\"true\"><mi>p</mi><mo>\u{2C6}</mo></mover></mrow>")
    }

    /// Each mark that Unicode and the palette have is the same as a pick from the palette, also in LaTeX and MathML.
    @Test func eachMarkIsThatOfThePalette() throws {
        let marks: [(String, Embellishment)] = [
            ("\u{305}", .overBar), ("\u{302}", .hat), ("\u{303}", .tilde), ("\u{306}", .arcSmile), ("\u{311}", .arcFrown),
            ("\u{307}", .dot), ("\u{308}", .dot2), ("\u{20DB}", .dot3), ("\u{20DC}", .dot4), ("\u{20D7}", .rightArrow),
            ("\u{20D6}", .leftArrow), ("\u{20E1}", .doubleArrow), ("\u{20D1}", .rightHarpoon), ("\u{20D0}", .leftHarpoon),
            ("\u{331}", .underBar), ("\u{332}", .underBar), ("\u{330}", .underTilde), ("\u{32E}", .underArcSmile),
            ("\u{32F}", .underArcFrown), ("\u{323}", .underDot), ("\u{324}", .underDot2), ("\u{20E8}", .underDot3),
            ("\u{20EF}", .underRightArrow), ("\u{20EE}", .underLeftArrow), ("\u{34D}", .underDoubleArrow),
            ("\u{20EC}", .underRightHarpoon), ("\u{20ED}", .underLeftHarpoon), ("\u{338}", .not), ("\u{336}", .strikeThrough),
            ("\u{20E5}", .slashDown),
        ]
        for (text, mark) in marks {
            let picked = EditorDriver(), pasted = EditorDriver(), typed = EditorDriver()
            picked.type("q")
            #expect(picked.view.perform(EditCommand.embellish(mark)))
            pasted.paste("q" + text)
            typed.view.insertText("q" + text, replacementRange: nowhere)
            #expect(pasted.state.equation == picked.state.equation && typed.state.equation == picked.state.equation, "\(mark)")
            let all = [picked, pasted, typed].map(\.state.equation)
            #expect(Set(all.map { LaTeXWriter.latex($0) }).count == 1 && Set(all.map { MathMLWriter.mathML($0) }).count == 1, "\(mark)")
            // One undo step.
            typed.view.undo(nil)
            #expect(typed.state.equation.root.isEmpty, "\(mark)")
        }
    }

    /// Two marks, a mark in TeX, and typed text that keeps the typing style.
    @Test func marksInTeXAndWithAStyle() {
        let e = EditorDriver()
        e.view.workspacePreferences.allowTeXEntry = true
        e.paste("\\frac{x\u{304}}{n}+v\u{20D7}^2")
        #expect(LaTeXWriter.latex(e.state.equation) == "\\frac{\\bar{x}}{n}+\\vec{v}^{2}")
        let d = EditorDriver()
        d.view.applyStyle(.style(.vectorMatrix))
        d.view.insertText("v\u{20D7}", replacementRange: nowhere)
        d.type("w")
        #expect(d.state.equation.root.items == [.char(Char("v", style: .vectorMatrix, embellishments: [.rightArrow])),
                                                .char(Char("w", style: .vectorMatrix))])
        let t = EditorDriver()
        t.paste("q\u{304}\u{302}")
        #expect(t.state.equation.root.items == [.char(Char("q", embellishments: [.overBar, .hat]))])
    }

    /// A mark that the palette does not have, and one with no letter, stay characters. A composed letter stays one.
    @Test func otherMarksStayAsTheyWere() {
        for (text, items) in [
            ("x\u{30A}", [Char("x"), Char("\u{30A}")]), // ring
            ("x\u{30A}\u{304}", [Char("x", embellishments: [.overBar]), Char("\u{30A}")]),
            ("\u{304}x", [Char("\u{304}"), Char("x")]), ("x \u{304}", [Char("x"), Char("\u{304}")]),
            ("e\u{301}=\u{338}", [Char("\u{E9}"), Char("\u{2260}")]),
        ] {
            let e = EditorDriver()
            e.paste(text)
            #expect(e.state.equation.root.items == items.map(Item.char), "\(e.text)")
        }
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

/// #604: pasted text has the same primes as typed text, also when its first character goes on the letter before it. With
/// the Text style on, an apostrophe stays one.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func pastedPrimes() {
    for own in ["\u{2019}", "'", "\u{2032}", "\u{2B9}", "\u{2BC}"] {
        let typed = EditorDriver(), pasted = EditorDriver()
        typed.view.insertText("f'(x)+g''", replacementRange: NSRange(location: NSNotFound, length: 0))
        pasted.paste("f\(own)(x) + g\(own)\(own)")
        #expect(pasted.state.equation == typed.state.equation && pasted.state.cursor == typed.state.cursor, "\(own)")
        pasted.press(.back)
        #expect(pasted.text == "f′(x)+g′")
        pasted.view.undo(nil); pasted.view.undo(nil)
        #expect(pasted.state.equation.root.isEmpty, "the paste is one step")
        let after = EditorDriver()
        after.type("f"); after.paste(own + "x")
        #expect(after.text == "f′x" && after.state.cursor.index == 2, "\(own)")
    }
    let quote = EditorDriver()
    quote.paste("\u{201C}a\u{201D}g\u{201D}")
    #expect(quote.text == "\u{201C}a\u{201D}g″")
    for apostrophe in ["'", "\u{2019}"] {
        let text = EditorDriver()
        text.view.applyStyle(.style(.text))
        text.paste("n\(apostrophe)t")
        #expect(text.state.equation.root.items[1] == .char(Char(apostrophe.unicodeScalars.first!, style: .text)))
        #expect(text.state.equation.root.withPrimesOnLetters() == nil)
    }
}
