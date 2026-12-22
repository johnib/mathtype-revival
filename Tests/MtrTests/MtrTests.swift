// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
import MathCore

/// A class in this module, so `Bundle(for:)` finds the test bundle.
private final class TestBundleMarker {}

/// The built `mtr`, next to the test bundle.
let mtrPath = Bundle(for: TestBundleMarker.self).bundleURL.deletingLastPathComponent().appendingPathComponent("mtr")

/// Runs the built `mtr` and returns its exit code and output.
func mtr(_ arguments: String...) throws -> (status: Int32, out: String, err: String) {
    let process = Process()
    process.executableURL = mtrPath
    process.arguments = arguments
    let out = Pipe(), err = Pipe()
    process.standardOutput = out
    process.standardError = err
    try process.run()
    let outData = out.fileHandleForReading.readDataToEndOfFile()
    let errData = err.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self))
}

@Test func versionPrintsTheReleaseVersion() throws {
    let r = try mtr("--version")
    #expect(r.status == 0)
    #expect(r.out == "mtr \(ReleaseVersion.version)\n")
    #expect(r.err.isEmpty)
}

@Test(arguments: ["help", "-h", "--help"])
func helpPrintsTheUsageAndSucceeds(_ flag: String) throws {
    let r = try mtr(flag)
    #expect(r.status == 0)
    #expect(r.out.hasPrefix("usage: mtr render"))
    #expect(r.err.isEmpty)
}

@Test(arguments: ["render", "dump", "latex", "mathml"])
func commandHelpPrintsThatCommandsUsage(_ command: String) throws {
    for arguments in [[command, "-h"], [command, "--help"], ["help", command]] {
        let r = try mtr(arguments[0], arguments[1])
        #expect(r.status == 0)
        #expect(r.out.hasPrefix("usage: mtr \(command) "))
        #expect(r.err.isEmpty)
    }
}

@Test func unknownCommandIsAUsageError() throws {
    let r = try mtr("frobnicate")
    #expect(r.status == 64)
    #expect(r.out.isEmpty)
    #expect(r.err.contains("usage: mtr render"))
}
