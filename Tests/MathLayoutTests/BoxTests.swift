// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
@testable import MathLayout

@Test(.timeLimit(.minutes(1))) func appendingKeepsBaselineAndTakesMaxExtents() {
    let a = Box(width: 5, ascent: 8, descent: 2)
    let b = Box(width: 3, ascent: 6, descent: 4)
    let c = a.appending(b)
    #expect(c == Box(width: 8, ascent: 8, descent: 4))
    #expect(c.height == 12)
}
