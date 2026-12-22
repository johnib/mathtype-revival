// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import MathLayout

// #294: without STIX Two Math the app says so and stops, instead of crashing.

@Test(.timeLimit(.minutes(1))) func aMissingMathFontIsAProblemNotACrash() {
    let missing = URL(fileURLWithPath: "/nonexistent/STIXTwoMath.otf")
    let problem = MathFont.problem(at: [missing])
    #expect(problem != nil)
    #expect(problem?.contains("STIX Two Math") == true)
    #expect(problem?.contains("https://github.com/stipub/stixfonts") == true, "says how to get it")
}

@Test(.timeLimit(.minutes(1))) func theSystemMathFontIsFoundAndHasNoProblem() {
    #expect(MathFont.problem() == nil, "this Mac has STIX Two Math")
    #expect(MathFont.fontURL() != nil)
}

/// A copy the user installed (not the system one) is used when the system file is gone.
@Test(.timeLimit(.minutes(1))) func theFirstLoadableCandidateWins() throws {
    let missing = URL(fileURLWithPath: "/nonexistent/STIXTwoMath.otf")
    let system = URL(fileURLWithPath: MathFont.systemFontPath)
    #expect(MathFont.firstLoadable([missing, system]) == system)
    #expect(MathFont.firstLoadable([missing]) == nil)
}
