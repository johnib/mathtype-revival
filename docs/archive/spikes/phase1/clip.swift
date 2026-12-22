// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
// put: write PDF to pasteboard. get: dump pasteboard types and PDF metadata.
let pb = NSPasteboard.general
if CommandLine.arguments[1] == "put" {
  let d = try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
  pb.clearContents(); pb.setData(d, forType: .pdf); print("put \(d.count) bytes")
} else {
  for t in pb.types ?? [] { print("type:", t.rawValue, pb.data(forType: t)?.count ?? 0) }
  if let d = pb.data(forType: .pdf) {
    try! d.write(to: URL(fileURLWithPath: "back.pdf"))
    let doc = CGPDFDocument(CGDataProvider(data: d as CFData)!)!
    if let info = doc.info { var s: CGPDFStringRef? = nil
      for k in ["Keywords","Subject","Creator","Producer"] { if CGPDFDictionaryGetString(info, k, &s), let v = CGPDFStringCopyTextString(s!) { print(k, "=", v) } } }
    let p = doc.page(at: 1)!; print("mediabox", p.getBoxRect(.mediaBox))
    print("has EQTEST1 bytes:", String(decoding: d, as: UTF8.self).contains("EQTEST1"))
  }
}
