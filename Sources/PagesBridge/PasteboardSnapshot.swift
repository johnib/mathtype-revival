import AppKit

/// A copy of every item and type on a pasteboard, to put the user's clipboard back after
/// the paste (insert) and the copy (edit again) that PagesHost does.
public struct PasteboardSnapshot {
    public let items: [[NSPasteboard.PasteboardType: Data]]

    @MainActor
    public init(_ pasteboard: NSPasteboard = .general) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let v = item.data(forType: t) { d[t] = v } }
            return d
        }
    }

    @MainActor
    public func restore(to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        let objs = items.map { types -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (t, v) in types { item.setData(v, forType: t) }
            return item
        }
        if !objs.isEmpty { pasteboard.writeObjects(objs) }
    }
}
