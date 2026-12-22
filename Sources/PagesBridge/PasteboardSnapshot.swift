// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import EditorUI

/// A copy of every item and type on a pasteboard, to put the user's clipboard back after
/// the paste (insert) and the copy (edit again) that PagesHost does.
///
/// It goes back as it was: the types in the same order (an app takes the first one that it knows),
/// with the marks that it had, such as a password manager's `ConcealedType`, and no new one. A mark
/// on the user's own content would tell other programs that it is not theirs or will go away.
///
/// Universal Clipboard brings it to the user's other devices, as before. Not when it came from one of
/// them: this Mac would offer that device its own copy, as a new one.
public struct PasteboardSnapshot {
    public let items: [[(type: NSPasteboard.PasteboardType, data: Data)]]

    @MainActor
    public init(_ pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in
                // A mark counts also without data.
                let data = item.data(forType: type) ?? (ClipboardMarks.isMark(type) ? Data() : nil)
                return data.map { (type, $0) }
            }
        }
    }

    @MainActor
    public func restore(to pasteboard: NSPasteboard) {
        let isRemote = items.contains { $0.contains { $0.type == ClipboardMarks.fromAnotherDevice } }
        // One item, the usual case: never there without its marks.
        if items.count == 1 { return ClipboardMarks.write(items[0], to: pasteboard, onThisMacOnly: isRemote) }
        pasteboard.prepareForNewContents(with: isRemote ? .currentHostOnly : [])
        let objs = items.map { types -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (t, v) in types { item.setData(v, forType: t) }
            return item
        }
        if !objs.isEmpty { pasteboard.writeObjects(objs) }
    }
}
