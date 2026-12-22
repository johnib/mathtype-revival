// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import Testing
@testable import EditorUI
@testable import PagesBridge

// #530: with a Hebrew keyboard on, Pages did not know the Control+F of the app, and every insert stopped.

/// The keys of an insert, and those of the equation dialog of Pages.
@MainActor private let sentKeys: [KeySender.Key] = [KeySender.Key.left, .right, .shiftLeft, .shiftRight].map(\.inTextOrder)
    + [.left, .right, .shiftLeft, .shiftRight, .backspace, .copy, .paste,
       KeySender.Key(kVK_ANSI_A, .maskCommand), PagesEquationDialog.openKey]

/// Each key that the app sends, on each layout of macOS: from the event that goes out, Pages finds its command.
@MainActor
@Test func pagesKnowsEachKeyOfTheAppOnEveryLayout() throws {
    #expect(MacLayouts.all.count > 100)
    for (name, layout) in MacLayouts.all {
        for key in sentKeys {
            // Dvorak, French…: a menu letter on another key (#529).
            if key.flags.contains(.maskCommand), KeyLayout.us.keys[key.code]!.command != layout.keys[key.code]!.command { continue }
            let input = FakeInput()
            try LiveSystem.$testInput.withValue(input) {
                try KeyLayout.$testLayout.withValue(layout) { try KeySender(gap: 0).posting(to: 42).send(key) }
            }
            let events = input.posted.map(\.event)
            #expect(events.prefix(2).map(\.type) == [.keyDown, .keyUp])
            #expect(input.posted.allSatisfy { $0.pid == 42 && OwnEvents.isOurs($0.event) })
            // After a string of its own: the key for the menus, which is not one that Pages knows.
            #expect(events.count == (PagesKeys.ownString(of: events[0]) == nil ? 2 : 4), "\(name) \(key)")
            #expect(events.dropFirst(2).allSatisfy { PagesKeys.command(of: $0, on: layout) == nil })
            for event in events.prefix(2) {
                #expect(PagesKeys.command(of: event, on: layout) == key, "\(name) \(key)")
            }
        }
    }
}

/// Pages shows its new selection about 1 s later after an event with a string of its own (measured). So an event has
/// one only where the layout gives another character for the key: on U.S. all of them go out as before.
@MainActor
@Test func anEventHasAStringOnlyWhereTheLayoutHasNotTheLetter() throws {
    for (name, layout) in MacLayouts.all {
        for key in sentKeys {
            let typed = layout.keys[key.code].map { key.flags.contains(.maskShift) ? $0.shift : $0.plain }
            let letter = KeyLayout.us.keys[key.code].map { key.flags.contains(.maskShift) ? $0.shift : $0.plain }
            let needsOne = key.flags.contains(.maskControl) && typed != letter
            let events = try KeyLayout.$testLayout.withValue(layout) { try KeySender.events(for: key) }
            #expect(events.allSatisfy { (PagesKeys.ownString(of: $0) != nil) == needsOne }, "\(name) \(key)")
            if ["US", "ABC", "British", "French", "German"].contains(name) { #expect(!needsOne) }
        }
    }
}

/// The key for the menus moves, selects, deletes and types nothing, on any layout: the key bindings of macOS have no
/// command for it. It is an F key (KANA has a space there).
@MainActor
@Test func theKeyForTheMenusDoesNothing() throws {
    let url = URL(filePath: "/System/Library/Frameworks/AppKit.framework/Resources/StandardKeyBinding.dict")
    let commands = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
    #expect(commands["^f"] as? String == "moveForward:")
    func does(_ key: String) -> String? { commands[key].map { "\($0)" }.flatMap { $0 == "noop:" ? nil : $0 } }
    let key = KeySender.Key.forTheMenus, f18 = String(UnicodeScalar(NSF18FunctionKey)!)
    #expect(does("^" + f18) == nil && does(f18) == nil)
    for (name, layout) in MacLayouts.all {
        let typed = HeldKey.translate(key.code, flags: [], layout: try #require(layout.data)) ?? ""
        #expect(does("^" + typed) == nil, "\(name)")
        #expect(!HeldKey.isPrintable(typed) || typed == " " && name == "KANA", "\(name) \(typed)")
        let events = try KeyLayout.$testLayout.withValue(layout) { try KeySender.events(for: key) }
        #expect(events.map(\.type) == [.keyDown, .keyUp])
        #expect(events.allSatisfy { PagesKeys.ownString(of: $0) == nil && $0.flags == .maskControl }, "\(name)")
    }
}

/// It comes directly after an event with a string, and only there. It is for Pages only, and the hold of the user's
/// keys knows it as ours.
@MainActor
@Test(arguments: ["US", "Hebrew-PC", "Hebrew", "Russian"])
func theKeyForTheMenusComesAfterAStringOnly(_ name: String) throws {
    let layout = try #require(MacLayouts.all[name]), input = FakeInput()
    try LiveSystem.$testInput.withValue(input) {
        try KeyLayout.$testLayout.withValue(layout) {
            let hold = KeyboardHold()
            hold.hold()
            defer { hold.releaseWithoutTyping() }
            var strings: [String] = []
            for key in sentKeys {
                let before = input.posted.count
                try KeySender(gap: 0).posting(to: 42).send(key)
                let new = input.posted.dropFirst(before).map(\.event)
                let codes = new.map { Int($0.getIntegerValueField(.keyboardEventKeycode)) }
                if let own = PagesKeys.ownString(of: new[0]) {
                    strings.append(own)
                    #expect(codes == [Int(key.code), Int(key.code), kVK_F18, kVK_F18])
                    #expect(new.map(\.type) == [.keyDown, .keyUp, .keyDown, .keyUp])
                } else {
                    #expect(codes == [Int(key.code), Int(key.code)])
                }
            }
            #expect(strings == (name == "US" ? [] : name == "Hebrew-PC" ? ["b", "f"] : ["b", "f", "B", "F"]))
            #expect(input.posted.allSatisfy { $0.pid == 42 && input.taps[0].passes($0.event.type, $0.event) })
            #expect(hold.kept.isEmpty)
        }
    }
}

/// The fake Pages sees what a program has set on an event, and not the string that macOS puts in, which is
/// of the layout of this Mac.
@MainActor
@Test func theFakePagesReadsTheCharactersOfTheEvent() throws {
    func event(_ code: Int, _ flags: CGEventFlags, _ text: String? = nil) throws -> CGEvent {
        let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: CGKeyCode(code), keyDown: true))
        e.flags = flags
        if let text { e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16)) }
        return e
    }
    let us = KeyLayout.us, hebrew = try #require(MacLayouts.all["Hebrew-PC"]), f = kVK_ANSI_F
    #expect(PagesKeys.ownString(of: try event(f, .maskControl)) == nil)
    #expect(PagesKeys.ownString(of: try event(f, .maskControl, "f")) == "f")
    #expect(PagesKeys.command(of: try event(f, .maskControl), on: us) == .right.inTextOrder)
    #expect(PagesKeys.command(of: try event(f, .maskControl), on: hebrew) == nil, "it types a Hebrew letter")
    #expect(PagesKeys.command(of: try event(f, [.maskControl, .maskShift]), on: hebrew) == .shiftRight.inTextOrder,
            "with Shift it types F")
    // The case and not the Shift flag: a wrong one selects the user's text, or loses the selection.
    #expect(PagesKeys.command(of: try event(f, [.maskControl, .maskShift], "f"), on: hebrew) == .right.inTextOrder)
    #expect(PagesKeys.command(of: try event(f, .maskControl, "F"), on: hebrew) == .shiftRight.inTextOrder)
    #expect(PagesKeys.command(of: try event(f, .maskControl, "\u{6}"), on: us) == nil, "the control character")
    #expect(PagesKeys.command(of: try event(kVK_ANSI_C, .maskCommand), on: hebrew) == .copy)
    #expect(PagesKeys.command(of: try event(kVK_ANSI_C, .maskCommand, "c"), on: hebrew) == nil, "a menu does not take it")
}
