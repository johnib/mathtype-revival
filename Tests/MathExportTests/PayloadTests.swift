import Testing
import MathCore
@testable import MathExport

@Test func payloadRoundTrip() throws {
    let s = try Payload.encode(Equation())
    #expect(s.hasPrefix("MTRV1:"))
    #expect(Payload.decode(s) == Equation())
}

@Test func payloadRejectsForeignStrings() {
    #expect(Payload.decode("{\"formatVersion\":1}") == nil)
    #expect(Payload.decode("MTRV1:not json") == nil)
}
