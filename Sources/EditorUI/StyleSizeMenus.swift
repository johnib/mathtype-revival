// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore

/// Style, Size and Format menus (docs/reference/mathtype6-mac-ui.md section 4).
@MainActor
public enum StyleSizeMenus {
    public struct Entry: Sendable {
        public let title: String
        public let key: String
        public let modifiers: NSEvent.ModifierFlags
    }

    /// Style menu choices with a fixed style, in menu order. Other... and Define... follow.
    public static let styles: [(StyleChoice, Entry)] = [
        (.math, Entry(title: "Math", key: "=", modifiers: [.command, .shift])),
        (.style(.text), Entry(title: "Text", key: "e", modifiers: [.command, .shift])),
        (.style(.function), Entry(title: "Function", key: "f", modifiers: [.command, .shift])),
        (.style(.variable), Entry(title: "Variable", key: "v", modifiers: [.command, .shift])),
        (.greek, Entry(title: "Greek", key: "g", modifiers: [.command, .shift])),
        (.style(.vectorMatrix), Entry(title: "Vector-Matrix", key: "b", modifiers: [.command, .shift])),
        (.style(.user1), Entry(title: "User 1", key: "u", modifiers: [.command, .shift])),
        (.style(.user2), Entry(title: "User 2", key: "u", modifiers: [.command, .shift, .option])),
    ]

    /// Size menu roles, in menu order. No default keys (reference section 4).
    public static let sizes: [(SizeRole, String)] = [
        (.full, "Full"), (.sub, "Subscript"), (.subSub, "Sub-subscript"), (.symbol, "Symbol"),
        (.subSymbol, "Sub-symbol"), (.user1, "User 1"), (.user2, "User 2"),
    ]

    public static let otherStyleTitle = "Other…"
    public static let otherSizeTitle = "Other…"
    public static let defineTitle = "Define…"
    public static let smallerTitle = "Smaller"
    public static let largerTitle = "Larger"
    public static let resetTitle = "Reset Smaller/Larger"
    public static let defineSpacingTitle = "Define Spacing…"

    /// The Style menu choice for a Cmd+Shift style shortcut.
    public static func choice(for name: EditorCommand.StyleName) -> StyleChoice {
        switch name {
        case .math: .math
        case .text: .style(.text)
        case .function: .style(.function)
        case .variable: .style(.variable)
        case .greek: .greek
        case .vectorMatrix: .style(.vectorMatrix)
        case .user1: .style(.user1)
        case .user2: .style(.user2)
        }
    }

    static func styleMenu() -> NSMenu {
        let m = NSMenu()
        for (i, (_, e)) in styles.enumerated() {
            let item = m.addItem(withTitle: e.title, action: #selector(EquationView.setStyleFromMenu(_:)),
                                 keyEquivalent: e.key)
            item.keyEquivalentModifierMask = e.modifiers
            item.tag = i
        }
        m.addItem(withTitle: otherStyleTitle, action: #selector(EditorWindowController.otherStyle(_:)), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: defineTitle, action: #selector(EditorWindowController.defineStyles(_:)), keyEquivalent: "")
        return m
    }

    static func sizeMenu() -> NSMenu {
        let m = NSMenu()
        for (i, (_, title)) in sizes.enumerated() {
            m.addItem(withTitle: title, action: #selector(EquationView.setSizeFromMenu(_:)), keyEquivalent: "").tag = i
        }
        m.addItem(withTitle: otherSizeTitle, action: #selector(EditorWindowController.otherSize(_:)), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: smallerTitle, action: #selector(EquationView.makeSmaller(_:)), keyEquivalent: "<")
        m.addItem(withTitle: largerTitle, action: #selector(EquationView.makeLarger(_:)), keyEquivalent: ">")
        m.addItem(withTitle: resetTitle, action: #selector(EquationView.resetSmallerLarger(_:)), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: defineTitle, action: #selector(EditorWindowController.defineSizes(_:)), keyEquivalent: "")
        return m
    }

    static func formatMenu() -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: defineSpacingTitle, action: #selector(EditorWindowController.defineSpacing(_:)),
                  keyEquivalent: "")
        return m
    }
}

// MARK: The style and the size of the selection

/// A character and the slot that it is in, which gives it a size and, in the Math style, a style.
struct SlotCharacter {
    let slot: Slot
    let index: Int
    let char: Char

    init?(slot: Slot, index: Int) {
        guard slot.items.indices.contains(index), let char = slot.items[index].char else { return nil }
        (self.slot, self.index, self.char) = (slot, index, char)
    }

    var sizeChoice: SizeChoice { char.sizeChoice ?? .role(slot.size) }
    /// For the status bar: in the Math style the one that the character has in its slot, such as Variable.
    var styleName: String { char.font != nil ? char.styleChoice.displayName : slot.resolved()[index].style.displayName }
}

extension EditorState {
    /// Each character of the selection, also inside its templates; nil: no selection. The status bar and the check marks
    /// of the Style and Size menus use it, so that they show the same (#597).
    var selectedCharacters: [SlotCharacter]? {
        guard let r = selection else { return nil }
        func all(_ slot: Slot, _ items: Range<Int>) -> [SlotCharacter] {
            items.flatMap { i -> [SlotCharacter] in
                guard let t = slot.items[i].template else { return [SlotCharacter(slot: slot, index: i)].compactMap { $0 } }
                return t.slots.flatMap { all($0, $0.items.indices) }
            }
        }
        return all(currentSlot, r)
    }
}

// MARK: Equation view: style and size

extension EquationView {
    /// Style menu or shortcut: restyles the selection or sets the typing style.
    @discardableResult
    public func applyStyle(_ choice: StyleChoice) -> Bool {
        guard completeTeXEntry() else { return false }
        var s = state
        guard s.applyStyle(choice) else { return false }
        state = s
        return true
    }

    @discardableResult
    public func applySize(_ choice: SizeChoice) -> Bool {
        guard completeTeXEntry() else { return false }
        var s = state
        guard s.applySize(choice) else { return false }
        state = s
        return true
    }

    /// Inserts an expression (a tabbed-bar cell) at the insertion point.
    @discardableResult
    public func insert(items: [Item], inTypingColor: Bool = false) -> Bool {
        guard completeTeXEntry() else { return false }
        var s = state
        guard s.insert(items: items, inTypingColor: inTypingColor) else { return false }
        state = s
        return true
    }

    @discardableResult
    public func stepSize(by delta: Int) -> Bool {
        guard completeTeXEntry() else { return false }
        var s = state
        guard s.stepSize(by: delta) else { return false }
        state = s
        return true
    }

    /// The style the Style menu checks: the selection's (nil if mixed), else the typing style.
    public var currentStyleChoice: StyleChoice? {
        guard let selected = state.selectedCharacters else { return state.typingAttributes.style }
        return Self.common(selected.map(\.char.styleChoice))
    }

    /// The size the Size menu checks: the selection's (nil if mixed), else the typing size.
    public var currentSizeChoice: SizeChoice? {
        guard let selected = state.selectedCharacters else { return state.typingAttributes.size ?? .role(state.currentSlot.size) }
        return Self.common(selected.map(\.sizeChoice))
    }

    private static func common<T: Equatable>(_ all: [T]) -> T? { all.allSatisfy { $0 == all[0] } ? all.first : nil }

    @objc public func setStyleFromMenu(_ sender: NSMenuItem) {
        guard StyleSizeMenus.styles.indices.contains(sender.tag) else { return }
        applyStyle(StyleSizeMenus.styles[sender.tag].0)
    }

    @objc public func setSizeFromMenu(_ sender: NSMenuItem) {
        guard StyleSizeMenus.sizes.indices.contains(sender.tag) else { return }
        applySize(.role(StyleSizeMenus.sizes[sender.tag].0))
    }

    @objc public func makeSmaller(_ sender: Any?) { stepSize(by: -1) }
    @objc public func makeLarger(_ sender: Any?) { stepSize(by: 1) }

    @objc public func resetSmallerLarger(_ sender: Any?) {
        guard completeTeXEntry() else { return }
        var s = state
        guard s.resetSizeSteps() else { return }
        state = s
    }

    /// Check marks for the Style and Size menus. Returns nil for other items.
    func validateStyleSize(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(setStyleFromMenu(_:)):
            let choice = StyleSizeMenus.styles.indices.contains(item.tag) ? StyleSizeMenus.styles[item.tag].0 : nil
            item.state = choice != nil && choice == currentStyleChoice ? .on : .off
            return true
        case #selector(setSizeFromMenu(_:)):
            let role = StyleSizeMenus.sizes.indices.contains(item.tag) ? StyleSizeMenus.sizes[item.tag].0 : nil
            item.state = role.map { SizeChoice.role($0) == currentSizeChoice } == true ? .on : .off
            return true
        case #selector(makeSmaller(_:)), #selector(makeLarger(_:)), #selector(resetSmallerLarger(_:)):
            return true
        default:
            return nil
        }
    }
}
