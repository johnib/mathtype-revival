// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import Testing
@testable import PagesBridge
import EditorUI

// A test run must not touch the keyboard, the hot keys or the clipboard of the Mac it runs on.
// Tests with a plain KeyboardHold started a real event tap: it held, dropped and typed again the
// keys a person typed at that moment, and those keys made the tests fail by chance.

/// The event taps of this process, from the list macOS keeps.
private func eventTapsOfThisProcess() -> Int {
    var count: UInt32 = 0
    guard CGGetEventTapList(0, nil, &count) == .success else { return -1 }
    var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count) + 16)
    guard CGGetEventTapList(UInt32(taps.count), &taps, &count) == .success else { return -1 }
    return taps.prefix(Int(count)).filter { $0.tappingProcess == getpid() }.count
}

/// Plain objects, as a new test would make them: nothing real behind them. The next test shows
/// that nothing in the run can change that.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["MTR_LIVE_PAGES"] != "1"))
func plainObjectsInATestTouchNothingReal() throws {
    let hold = KeyboardHold()
    hold.allowedFront = { _ in false } // should this test ever fail: the real keys pass
    hold.arm()
    hold.hold()
    defer { hold.release(); hold.disarm() }
    #expect(KeyboardHold.tapState == .ready) // it has a tap (a real one needs a permission)
    #expect(eventTapsOfThisProcess() == 0)
    // macOS refuses the same hot key a second time.
    let keys = (0..<2).map { _ in HotKey(keyCode: UInt32(kVK_F18), modifiers: UInt32(cmdKey | optionKey | shiftKey)) {} }
    #expect(throws: Never.self) { for k in keys { try k.register() } }
    #expect(UserClipboard.pasteboard.name != .general)
}

/// Only the app turns the real keyboard and clipboard on, and no other code goes around the
/// switch, in the app or in a test.
@Test func onlyTheAppTurnsTheRealSystemOn() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    /// The call, and the only files that may have it.
    let rules: [(call: String, files: Set<String>)] = [
        (#"tapCreate\w*\("#, ["LiveSystem.swift"]),
        (#"\.post\(tap"#, ["LiveSystem.swift"]),
        (#"postToPid\("#, ["LiveSystem.swift"]),
        (#"\bRegisterEventHotKey\("#, ["LiveSystem.swift"]),
        // Up to 0.5 s late: see `MousePresses`.
        (#"\bcounterForEventType\b|\bsecondsSinceLastEventType\b"#, []),
        (#"(NSPasteboard|[=:({?])\s*\.general\b"#, ["UserClipboard.swift"]),
        (#"\buseGeneral\("#, ["UserClipboard.swift", "LiveSystem.swift"]),
        (#"\bfollowTheMac\("#, ["KeyLayout.swift", "LiveSystem.swift"]),
        // The layout in use: a test that reads it fails when the user has another one. `followTheMac` turns it on.
        (#"\bTISCopy\w*\("#, ["KeyLayout.swift"]),
        (#"\bTISSelectInputSource\b"#, []),
        (#"LiveSystem\.turnOn\("#, ["main.swift", "LivePagesFallbackTests.swift"]),
    ]
    /// Not in a test: these take the front from the user's app.
    let notInTests = #"\.activate\(|activateIgnoringOtherApps|yieldActivation\(|openApplication\(|NSWorkspace\.shared\.open\("#
    var scanned = 0
    var wrong: [String] = []
    for folder in ["Sources", "Tests"] {
        let files = try #require(FileManager.default.enumerator(at: root.appending(path: folder), includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" && file.lastPathComponent != "RealSystemSafetyTests.swift" {
            scanned += 1
            let name = file.lastPathComponent
            for (i, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                let code = line.components(separatedBy: "//").first ?? ""
                func has(_ pattern: String) -> Bool { code.range(of: pattern, options: .regularExpression) != nil }
                if rules.contains(where: { !$0.files.contains(name) && has($0.call) })
                    || (folder == "Tests" && name != "WindowSafetyTests.swift" && has(notInTests)) {
                    wrong.append("\(name):\(i + 1) \(code.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
    }
    #expect(scanned > 100, "the scan found the files")
    #expect(wrong.isEmpty, "\(wrong.joined(separator: "\n"))")

    // The app does turn it on, before the delegate makes its key hold.
    let main = try String(contentsOf: root.appending(path: "Sources/MathTypeRevival/main.swift"), encoding: .utf8)
    let on = try #require(main.range(of: "    LiveSystem.turnOn()"))
    let delegate = try #require(main.range(of: "AppDelegate(settings: .shared)"))
    #expect(on.lowerBound < delegate.lowerBound)
    // The manual test against Pages does it only when it is asked for.
    let live = try String(contentsOf: root.appending(path: "Tests/PagesBridgeTests/LivePagesFallbackTests.swift"), encoding: .utf8)
    #expect(live.contains(#"@Test(.enabled(if: ProcessInfo.processInfo.environment["MTR_LIVE_PAGES"] == "1"))"#))
    #expect(live.components(separatedBy: "@Test").count == 2)
}

// MARK: The way to the keyboard, through a fake one

@MainActor
private func key(_ code: Int, _ text: String, _ flags: CGEventFlags = []) throws -> CGEvent {
    let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                 virtualKey: CGKeyCode(code), keyDown: true))
    e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
    e.flags = flags
    return e
}

/// The hold's tap is up only while held. The keys it dropped are typed again after the release,
/// in order and marked as ours.
@MainActor
@Test func theHoldTakesTheKeysFromItsTapAndPostsThemAgain() throws {
    let input = FakeInput()
    try LiveSystem.$testInput.withValue(input) {
        let hold = KeyboardHold()
        hold.frontmost = { getpid() }
        hold.hold()
        let tap = try #require(input.taps.first)
        #expect(tap.isUp)
        #expect(!tap.passes(.keyDown, try key(kVK_ANSI_X, "x")))
        #expect(!tap.passes(.keyDown, try key(kVK_LeftArrow, "\u{F702}")))
        #expect(input.posted.isEmpty)
        hold.release()
        #expect(!tap.isUp)
        #expect(input.taps.count == 1)
        let downs = input.posted.map(\.event).filter { $0.type == .keyDown }
        #expect(downs.map { HeldKey($0).text } == ["x", nil])
        #expect(downs.last.map { HeldKey($0).keyCode } == CGKeyCode(kVK_LeftArrow))
        #expect(input.posted.count == 4) // each key down and up
        #expect(input.posted.allSatisfy { OwnEvents.isOurs($0.event) && $0.pid == nil })
    }
}

/// While Cmd+E is ours, one tap stays up between the holds.
@MainActor
@Test func theArmedHoldKeepsItsTapBetweenHolds() throws {
    let input = FakeInput()
    LiveSystem.$testInput.withValue(input) {
        let hold = KeyboardHold.forOpen()
        hold.arm()
        hold.hold()
        hold.release()
        #expect(input.taps.map(\.isUp) == [true])
        hold.disarm()
        #expect(input.taps.map(\.isUp) == [false])
    }
}

/// macOS turns off a tap that was slow: the hold turns it on again.
@MainActor
@Test func aTapThatMacOSTurnedOffIsTurnedOnAgain() throws {
    let input = FakeInput()
    try LiveSystem.$testInput.withValue(input) {
        let hold = KeyboardHold()
        hold.hold()
        defer { hold.release() }
        let tap = try #require(input.taps.first)
        #expect(tap.passes(.tapDisabledByTimeout, try key(kVK_ANSI_X, "x")))
        #expect(tap.enables == 1)
        #expect(hold.timeouts == 1)
    }
}

/// #191: our keys go to the app they are for, never to the one in front.
@MainActor
@Test func ourKeysGoToTheirAppOnly() throws {
    let input = FakeInput()
    try LiveSystem.$testInput.withValue(input) { try KeySender(gap: 0).posting(to: 42).send(.paste) }
    #expect(input.posted.map(\.event.type) == [.keyDown, .keyUp])
    #expect(input.posted.allSatisfy { $0.pid == 42 && $0.event.flags.contains(.maskCommand) && OwnEvents.isOurs($0.event) })
}

/// Settings of a test are in a folder of their own, which the test deletes (`testDefaults`). With a name and no path, macOS
/// keeps them in ~/Library/Preferences for ever, one file more for each run (#618).
@Test func noTestLeavesSettingsOnTheMac() throws {
    let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    /// What makes or writes settings, and what a line with it must have.
    let isAPath = #"suiteName: (OwnDefaults\.suite\(|\w+\.appending\(path: "settings"\)\.path\))"#
    let writes = #"EditorSettings\.shared|settings: \.shared|defaults: \.standard|UserDefaults\(suiteName:|UserDefaults\.standard\b|\bsetPersistentDomain\(|CFPreferencesSet\w+\("#
    var scanned = 0, wrong: [String] = []
    for case let file as URL in try #require(FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil))
    where file.pathExtension == "swift" && file.lastPathComponent != "RealSystemSafetyTests.swift" {
        scanned += 1
        for (i, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
            let code = line.components(separatedBy: "//").first ?? ""
            guard code.range(of: writes, options: .regularExpression) != nil,
                  code.range(of: isAPath, options: .regularExpression) == nil else { continue }
            wrong.append("\(file.lastPathComponent):\(i + 1) \(code.trimmingCharacters(in: .whitespaces))")
        }
    }
    #expect(scanned > 100, "the scan found the files")
    #expect(wrong.isEmpty, "use testDefaults:\n\(wrong.joined(separator: "\n"))")

    // No test gets the settings of the user without a word: they are the default of no parameter.
    let sources = tests.deletingLastPathComponent().appending(path: "Sources")
    for case let file as URL in try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    where file.pathExtension == "swift" {
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.range(of: #"EditorSettings = (\.|EditorSettings\.)shared"#, options: .regularExpression) == nil, "\(file.lastPathComponent)")
    }
}
