// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
import MathCore

// #526: the function names that go with an equation.

private func equation(_ text: String) -> Equation { Equation(root: Slot(text: text)) }

/// The upright letters of the top slot, with `names` recognized.
private func upright(_ e: Equation, _ names: [String]) -> String {
    AutoStyle.$recognized.withValue(names) {
        let styles = e.root.resolved()
        return String(String.UnicodeScalarView(zip(e.root.items, styles).compactMap { $1.style == .function ? $0.char?.scalar : nil }))
    }
}

@Test func theNamesThatAnEquationUses() {
    let names = AutoStyle.functionNames
    #expect(equation("sinhx+logx").recognizedNames(from: names) == ["sinh", "log"], "not sin: sinh is longer")
    #expect(equation("abc").recognizedNames(from: names) == [])
    let nested = Equation(root: Slot(items: [.template(Template(.fraction, [Slot(text: "cosx"), Slot(text: "si")])), .char(Char("n"))]))
    #expect(nested.recognizedNames(from: names) == ["cos"], "in each slot, not over its edge")
    let styled = Equation(root: Slot(items: "sin".unicodeScalars.map { .char(Char($0, style: .variable)) }))
    #expect(styled.recognizedNames(from: names) == [], "a chosen style is not a recognized name")
}

@Test(arguments: [
    ("erfx+sinx", ["erf", "sin"], ["cos", "sin"]),   // a name less
    ("erfx+sinx", ["sin"], ["erf", "sin", "cos"]),   // a name more, which the equation has in italics
    ("sinhx", ["sin"], ["sinh", "sin"]),             // a longer name would take over
    ("arcsinx", ["arcsin"], ["sin", "arcsin"]),      // a name inside another one: no change
    ("abx", [], ["ab", "bx"]),
])
func anEquationReadsTheSameWithAnotherList(_ text: String, _ used: [String], _ list: [String]) {
    let e = equation(text)
    let names = e.namesToRecognize(used: used, from: list)
    #expect(upright(e, names) == upright(e, used))
    #expect(e.recognizedNames(from: names) == e.recognizedNames(from: used))
    #expect(names == AutoStyle.sortedFunctions(names))
    // The names that the equation does not have still work in it.
    for name in list where !text.contains(name) { #expect(names.contains(name)) }
}

@Test func aNameInsideAUsedNameStaysInTheList() {
    #expect(equation("arcsinx").namesToRecognize(used: ["arcsin"], from: ["sin", "arcsin"]) == ["arcsin", "sin"])
}

@Test func functionNamesRoundTripInTheJSON() throws {
    var e = equation("erfx")
    for names in [nil, [], ["erf", "sin"]] as [[String]?] {
        e.functions = names
        #expect(try EquationCodec.decode(EquationCodec.encode(e)) == e)
    }
    #expect(e.formatVersion == 6)
    // Bad names drop the list, not the equation.
    for bad in [#"["a1"]"#, #"[""]"#, #"["abcdefghijklmnop"]"#, "7", "[" + Array(repeating: #""a""#, count: 300).joined(separator: ",") + "]"] {
        let json = #"{"formatVersion":6,"root":{"size":"full","items":[]},"functions":\#(bad)}"#
        #expect(try EquationCodec.decode(Data(json.utf8)).functions == nil)
    }
}
