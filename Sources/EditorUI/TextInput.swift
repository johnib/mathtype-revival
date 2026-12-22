// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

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
