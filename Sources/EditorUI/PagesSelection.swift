// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathExport

/// Finds our equation in what Pages puts on the pasteboard for Cmd+C.
///
/// Pages makes a new PDF for `com.adobe.pdf` (our metadata is lost), but it also writes the
/// original PDF byte for byte: as `com.apple.apps.content-language.resource-<sha1>` when the
/// picture is selected as an object, and as one of `com.apple.iWork.TSPData.*` when it is
/// selected as text (docs/archive/phase1-results.md). Only those types count: a `com.adobe.pdf` with
/// our payload did not come from Pages (another app, or our own Edit > Copy, #35).
/// Lives in EditorUI so Edit > Paste can read it too (#70); PagesBridge uses it for edit again.
public enum PagesSelection {
    public static let objectTypePrefix = "com.apple.apps.content-language.resource-"
    public static let typePrefixes = [objectTypePrefix, "com.apple.iWork.TSPData"]

    public struct Found {
        public var data: Data
        public var contents: EquationPDFContents
        /// The picture was copied as an object (a click on it), not as a text character.
        public var isObjectSelection: Bool
    }

    /// Pasteboard types that can hold the original PDF, in pasteboard order.
    public static func candidateTypes(_ types: [NSPasteboard.PasteboardType]) -> [NSPasteboard.PasteboardType] {
        types.filter { t in typePrefixes.contains { t.rawValue.hasPrefix($0) } }
    }

    /// Pages wrote what is on `pasteboard`: each copy in Pages, text or picture, has its own types
    /// (`com.apple.iWork.TSPNativeData`, `com.apple.iWork.pasteboardState...`).
    @MainActor
    public static func isFromPages(_ pasteboard: NSPasteboard) -> Bool {
        let types = pasteboard.types ?? []
        // Pages on another device: the user's copy, not an answer to our Cmd+C.
        return !types.contains(ClipboardMarks.fromAnotherDevice) && types.contains {
            $0.rawValue.hasPrefix("com.apple.iWork.") || $0.rawValue.hasPrefix(objectTypePrefix)
        }
    }

    /// The first PDF on `pasteboard` that carries an MTRV1 payload.
    @MainActor
    public static func equationPDF(on pasteboard: NSPasteboard) -> Found? {
        for item in pasteboard.pasteboardItems ?? [] {
            for t in candidateTypes(item.types) {
                guard let data = item.data(forType: t), isPDF(data), let c = PDFReader.read(data) else { continue }
                return Found(data: data, contents: c, isObjectSelection: t.rawValue.hasPrefix(objectTypePrefix))
            }
        }
        return nil
    }

    static func isPDF(_ data: Data) -> Bool { data.prefix(5) == Data("%PDF-".utf8) }
}
