// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// A release-built binary for scripts/tests/symbolicate-test.sh: the test reads the address of
// `deepFrame` and expects the script to name this file and line.
@inline(never)
func deepFrame(_ n: Int) -> Int {
    if n > 1_000 { fatalError("unreachable in the test") } // line 5
    return n * 2
}

print(deepFrame(Int(CommandLine.arguments.count)))
#if OTHER
print("another build, so another UUID")
#endif
