import Carbon.HIToolbox
import Testing
@testable import PagesBridge

/// #293: when Cmd+E cannot be registered, the app hears about it once, with the error.
@MainActor
@Test func theHotKeyGateReportsARegistrationFailureOnce() throws {
    // A rare key, taken first by another registration in this process.
    let code = UInt32(kVK_F19), mods = UInt32(cmdKey | optionKey | shiftKey)
    let first = HotKey(keyCode: code, modifiers: mods) {}
    try first.register()
    defer { first.unregister() }
    let gate = AppGatedHotKey(hotKey: HotKey(keyCode: code, modifiers: mods) {}, bundleIDs: ["com.example.app"])
    var errors: [PagesBridgeError] = []
    gate.onError = { errors.append(($0 as? PagesBridgeError) ?? .hotKeyRegistration(0)) }
    gate.update(frontmost: "com.example.app")
    gate.update(frontmost: "com.example.app")
    #expect(errors.count == 1, "one message, not one per activation")
    #expect(errors.first?.code == .hotKeyRegistration)
    #expect(gate.lastError != nil)
}
