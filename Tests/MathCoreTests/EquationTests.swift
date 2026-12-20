import Foundation
import Testing
@testable import MathCore

@Test func equationJSONRoundTrip() throws {
    let eq = Equation()
    let data = try JSONEncoder().encode(eq)
    #expect(try JSONDecoder().decode(Equation.self, from: data) == eq)
    #expect(eq.formatVersion == Equation.currentFormatVersion)
}
