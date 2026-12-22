// SPDX-License-Identifier: LicenseRef-MITNC-1.0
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

// #436: the equation's own sizes and spacing go into the payload too.

@Test func equationSizesAndSpacingRoundTripInTheJSON() throws {
    var eq = Equation(root: Slot(text: "ab"))
    eq.sizes = SizeDefinition(full: 14, percent: ["symbol": 250, "sub": 60], increment: 2)
    eq.spacing = ["lineSpacing": 200, "subscriptDepth": 30]
    let data = try EquationCodec.encode(eq)
    let back = try EquationCodec.decode(data)
    #expect(back.sizes == eq.sizes)
    #expect(back.spacing == eq.spacing)
    #expect(back == eq)
    let plain = String(decoding: try EquationCodec.encode(Equation(root: Slot(text: "x"))), as: UTF8.self)
    #expect(!plain.contains("sizes") && !plain.contains("spacing"))
}

/// Out-of-range or too many values drop that table, not the equation.
@Test func badSizeAndSpacingDefinitionsAreDropped() throws {
    func decode(_ extra: String) throws -> Equation {
        try EquationCodec.decode(Data(#"{"formatVersion":6,"root":{"size":"full","items":[]},\#(extra)}"#.utf8))
    }
    #expect(try decode(#""sizes":{"full":0,"percent":{},"increment":1}"#).sizes == nil)
    #expect(try decode(#""sizes":{"full":12,"percent":{"symbol":1e9},"increment":1}"#).sizes == nil)
    #expect(try decode(#""sizes":{"full":12,"percent":{"symbol":150},"increment":1}"#).sizes != nil)
    #expect(try decode(#""spacing":{"lineSpacing":-5}"#).spacing == nil)
    let many = (0..<100).map { #""d\#($0)":10"# }.joined(separator: ",")
    #expect(try decode(#""spacing":{\#(many)}"#).spacing == nil)
}
