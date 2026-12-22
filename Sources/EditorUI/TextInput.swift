// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore

extension String {
    /// The text with each letter and its accents as one character, where there is one: `e` and U+0301 become `é`
    /// (#568). A character with no accent of its own stays as it is: the canonical form of some signs is another sign.
    var withComposedAccents: String {
        String(map { c -> Character in
            guard c.unicodeScalars.count > 1 else { return c }
            let composed = String(c).precomposedStringWithCanonicalMapping
            return composed.unicodeScalars.count < c.unicodeScalars.count ? Character(composed) : c
        })
    }
}

/// The text that the text system of macOS sees, for the ranges of NSTextInputClient in UTF-16 units: the slot with the
/// insertion point, with one object character for a template, or the open TeX entry (#569).
extension EquationView {
    var inputText: String { texEntry ?? String(state.currentSlot.items.map { Character($0.char?.scalar ?? "\u{FFFC}") }) }

    /// Where each gap of the slot is in `inputText`.
    var inputOffsets: [Int] {
        state.currentSlot.items.reduce(into: [0]) { $0.append($0.last! + ($1.char.map { UTF16.width($0.scalar) } ?? 1)) }
    }

    /// The gaps of the slot around `range`, or nil if it is not in the text.
    func gaps(in range: NSRange) -> Range<Int>? {
        let offsets = inputOffsets
        guard range.location >= 0, range.length >= 0, range.location <= offsets.last!, range.length <= offsets.last! - range.location,
              let low = offsets.lastIndex(where: { $0 <= range.location }), let high = offsets.firstIndex(where: { $0 >= range.upperBound })
        else { return nil }
        return low..<max(low, high)
    }
}
