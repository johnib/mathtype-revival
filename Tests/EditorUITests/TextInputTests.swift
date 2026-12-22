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
}
