import AppKit
import MathExport

/// Finds our equation in what Pages puts on the pasteboard for Cmd+C.
///
/// Pages makes a new PDF for `com.adobe.pdf` (our metadata is lost), but it also writes the
/// original PDF byte for byte: as `com.apple.apps.content-language.resource-<sha1>` when the
/// picture is selected as an object, and as one of `com.apple.iWork.TSPData.*` when it is
/// selected as text (docs/phase1-results.md).
public enum PagesSelection {
    public static let typePrefixes = ["com.apple.apps.content-language.resource-", "com.apple.iWork.TSPData"]

    /// Pasteboard types that can hold the original PDF, in search order. `com.adobe.pdf` last.
    public static func candidateTypes(_ types: [NSPasteboard.PasteboardType]) -> [NSPasteboard.PasteboardType] {
        let ours = types.filter { t in typePrefixes.contains { t.rawValue.hasPrefix($0) } }
        return ours + types.filter { $0 == .pdf }
    }

    /// The first PDF on `pasteboard` that carries an MTRV1 payload.
    @MainActor
    public static func equationPDF(on pasteboard: NSPasteboard = .general) -> (data: Data, contents: EquationPDFContents)? {
        for item in pasteboard.pasteboardItems ?? [] {
            for t in candidateTypes(item.types) {
                guard let data = item.data(forType: t), isPDF(data), let c = PDFReader.read(data) else { continue }
                return (data, c)
            }
        }
        return nil
    }

    static func isPDF(_ data: Data) -> Bool { data.prefix(5) == Data("%PDF-".utf8) }
}
