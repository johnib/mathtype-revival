// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// Turns key-down events into editor commands.
///
/// How the EquationView (M1) uses it:
/// ```swift
/// let keys = EditorKeyHandler()
///
/// override func performKeyEquivalent(with event: NSEvent) -> Bool {
///     handleKey(event) || super.performKeyEquivalent(with: event)
/// }
/// override func keyDown(with event: NSEvent) {
///     if !handleKey(event) { interpretKeyEvents([event]) }  // NSTextInputClient path
/// }
/// private func handleKey(_ event: NSEvent) -> Bool {
///     let result = keys.handle(event)
///     statusBar.prefix = keys.pendingPrefixDescription   // "⌘T…" or nil
///     switch result {
///     case .command(let c): perform(c); return true
///     case .prefixPending: return true
///     case .cancelled: NSSound.beep(); return true
///     case .passThrough: return false
///     }
/// }
/// ```
/// Call it from both methods: Cmd/Control strokes reach `performKeyEquivalent`
/// before the menu, and the plain second key of a sequence (Cmd+T, then N)
/// reaches `keyDown`. An event that returned true is consumed, so it is not
/// seen twice.
@MainActor
public final class EditorKeyHandler {
    public enum Handling: Hashable, Sendable {
        case command(EditorCommand)
        case prefixPending
        case cancelled
        case passThrough

        public var command: EditorCommand? {
            if case .command(let c) = self { return c }
            return nil
        }
    }

    public private(set) var matcher: KeySequenceMatcher

    public init(table: KeyBindingTable = .standard) {
        matcher = KeySequenceMatcher(table: table)
    }

    public var pendingPrefixDescription: String? { matcher.pendingPrefixDescription }

    /// Customize Keyboard (#234): the table with the user's keys.
    public func setTable(_ table: KeyBindingTable) { matcher = KeySequenceMatcher(table: table) }

    public func reset() { matcher.reset() }

    public func handle(_ event: NSEvent) -> Handling {
        guard event.type == .keyDown else { return .passThrough }
        let input = KeyInput(
            keyCode: event.keyCode,
            modifiers: KeyStroke.Modifiers(event.modifierFlags),
            characters: event.characters ?? "",
            charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
            layout: .current)
        switch matcher.feed(input) {
        case .command(let c): return .command(c)
        case .pending: return .prefixPending
        case .cancelled: return .cancelled
        case .unmatched: return .passThrough
        }
    }
}
