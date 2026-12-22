// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
@testable import MathCore

// #222: Preferences > Functions Recognized: the list the Math style recognizes.

@Test func recognizedFunctionsComeFromTheList() {
    let s = Slot(text: "erfx")
    #expect(s.resolved().allSatisfy { $0.style == .variable }, "erf is not a built-in function")
    AutoStyle.$recognized.withValue(AutoStyle.sortedFunctions(["erf"] + AutoStyle.functionNames)) {
        #expect(s.resolved().map(\.style) == [.function, .function, .function, .variable])
        #expect(s.resolved()[2].endsFunction)
    }
    // Removed from the list: sin is letters again.
    AutoStyle.$recognized.withValue(AutoStyle.sortedFunctions(AutoStyle.functionNames.filter { $0 != "sin" })) {
        #expect(Slot(text: "sinx").resolved().allSatisfy { $0.style == .variable })
    }
    #expect(Slot(text: "sinx").resolved()[0].style == .function, "the default list")
}

/// MathType 7 docs (DL7): up to 15 letters, accented or not; no punctuation, digits or operators.
@Test func functionNameRules() {
    #expect(AutoStyle.isValidFunctionName("erf"))
    #expect(AutoStyle.isValidFunctionName("sgné"))
    #expect(!AutoStyle.isValidFunctionName(""))
    #expect(!AutoStyle.isValidFunctionName("log2"))
    #expect(!AutoStyle.isValidFunctionName("a-b"))
    #expect(!AutoStyle.isValidFunctionName(String(repeating: "a", count: 16)))
    #expect(AutoStyle.sortedFunctions(["ab", "abc", "a"]) == ["abc", "ab", "a"])
}
