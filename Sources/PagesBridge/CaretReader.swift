import AppKit
import ApplicationServices

/// Where the text caret is in the front Pages document, read through AX.
public struct Caret: Equatable, Sendable {
    /// The selected range of the focused text (length 0: a caret).
    public var location: Int
    public var length: Int
    /// The character before the caret is a picture (U+FFFC), when AX tells; nil when it does not.
    public var afterPicture: Bool?

    public init(location: Int, length: Int, afterPicture: Bool?) {
        self.location = location
        self.length = length
        self.afterPicture = afterPicture
    }
}

/// Reads the caret. `AXCaretReader` asks Pages; tests use a fake.
@MainActor
public protocol CaretReading {
    /// nil when there is no focused text (or AX does not answer).
    func caret(pid: pid_t) -> Caret?
}

/// The focused text element's AXSelectedTextRange, and the character before it.
public struct AXCaretReader: CaretReading {
    public var timeout: Float = 1.0

    public init() {}

    public func caret(pid: pid_t) -> Caret? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXElement.application(pid: pid, messagingTimeout: timeout)
        guard let focused = app.element(kAXFocusedUIElementAttribute),
              let v = focused.value(kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(v as! AXValue, .cfRange, &range) else { return nil } // swiftlint:disable:this force_cast
        var before: Bool?
        if range.location > 0, let s = Self.string(focused, CFRange(location: range.location - 1, length: 1)) {
            before = s == Self.objectReplacement
        } else if range.location == 0 {
            before = false
        }
        return Caret(location: range.location, length: range.length, afterPicture: before)
    }

    static let objectReplacement = "\u{FFFC}"

    private static func string(_ e: AXElement, _ r: CFRange) -> String? {
        var r = r
        guard let param = AXValueCreate(.cfRange, &r) else { return nil }
        var out: AnyObject?
        guard AXUIElementCopyParameterizedAttributeValue(
            e.ref, kAXStringForRangeParameterizedAttribute as CFString, param, &out) == .success
        else { return nil }
        return out as? String
    }
}
