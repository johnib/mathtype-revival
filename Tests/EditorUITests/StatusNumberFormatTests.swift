// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import EditorUI

// #297: the status bar writes point sizes in the user's number format.

@Test(.noVisibleWindows) func statusBarPointSizesFollowTheLocale() {
    let us = Locale(identifier: "en_US"), de = Locale(identifier: "de_DE")
    #expect(StatusText.format(10.5, locale: us) == "10.5")
    #expect(StatusText.format(10.5, locale: de) == "10,5", "German decimal comma")
    #expect(StatusText.format(12, locale: de) == "12")
    #expect(StatusText.format(6.96, locale: de) == "7", "one decimal at most")
    #expect(StatusText.format(1234.5, locale: us) == "1234.5", "no grouping")
}
