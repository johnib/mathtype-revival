import Foundation
import Testing
@testable import MathCore

// #429: an equation keeps its own style definitions (Style > Define with "Use for new equations"
// off) in its payload, so they come back when it is opened again.

@Test func equationStylesRoundTripInTheJSON() throws {
    var eq = Equation(root: Slot(text: "ab"))
    eq.styles = ["text": StyleDefinition("Times New Roman", bold: false, italic: true),
                 "user2": StyleDefinition("Times New Roman", bold: true, italic: false)]
    let data = try EquationCodec.encode(eq)
    let json = String(decoding: data, as: UTF8.self)
    #expect(json.contains(#""styles""#))
    #expect(json.contains(#""formatVersion":6"#))
    let back = try EquationCodec.decode(data)
    #expect(back.styles == eq.styles)
    #expect(back == eq)
}

@Test func anEquationWithoutItsOwnStylesWritesNoStylesKey() throws {
    let json = String(decoding: try EquationCodec.encode(Equation(root: Slot(text: "x"))), as: UTF8.self)
    #expect(!json.contains("styles"))
    // A version 5 payload (before #429) reads with no styles.
    let old = try EquationCodec.decode(Data(#"{"formatVersion":5,"root":{"size":"full","items":[{"char":{"ch":"x"}}]}}"#.utf8))
    #expect(old.styles == nil)
}

/// Bad style data is dropped, not the equation: too many entries or a family name too long.
@Test func badStyleDefinitionsAreDropped() throws {
    let long = String(repeating: "F", count: 300)
    let tooLong = #"{"formatVersion":6,"root":{"size":"full","items":[]},"styles":{"text":{"family":"\#(long)","bold":false,"italic":true}}}"#
    #expect(try EquationCodec.decode(Data(tooLong.utf8)).styles == nil)
    let many = (0..<40).map { #""s\#($0)":{"family":"F","bold":false,"italic":false}"# }.joined(separator: ",")
    let tooMany = #"{"formatVersion":6,"root":{"size":"full","items":[]},"styles":{\#(many)}}"#
    #expect(try EquationCodec.decode(Data(tooMany.utf8)).styles == nil)
}
