// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import EditorUI
@testable import PagesBridge

/// For a fake Pages that records keys: what Cmd+V put in last, and what Cmd+C copies after it. A commit pastes
/// the mark as plain text, then the equation over it (#554).
@MainActor
final class LastPaste {
    /// The PDF of the last equation.
    private(set) var picture: Data?
    /// The rich text of the last equation.
    private(set) var rtfd: Data?
    /// How many equations went in.
    private(set) var equations = 0
    private var mark: String?
    /// The caret is between the equation and its U+200B: Shift+Left selects the equation alone.
    private var alone = false

    func keySent(_ key: KeySender.Key, _ pasteboard: NSPasteboard) {
        switch key {
        case .paste:
            alone = false
            if let pdf = pasteboard.data(forType: .pdf) {
                (picture, rtfd, mark) = (pdf, pasteboard.data(forType: .rtfd), nil)
                equations += 1
            } else {
                mark = pasteboard.string(forType: .string)
            }
        case .left: alone = true
        case .right: alone = false
        default: break
        }
    }

    /// The rich text of the selection that the app makes after a paste.
    var selected: String { mark ?? (alone ? "\u{FFFC}" : "\u{FFFC}\u{200B}") }

    func forget() { (mark, equations) = (nil, 0) }

    /// The mark went in, and the equation is not over it yet.
    var isMark: Bool { mark != nil }

    func copy(to pasteboard: NSPasteboard) {
        pagesCopy(rich: selected, plain: " ", pdf: mark == nil ? picture : nil, to: pasteboard)
    }
}
