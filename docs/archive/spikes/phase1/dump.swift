// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
let pb = NSPasteboard.general
for t in pb.types ?? [] { print("type:", t.rawValue, pb.data(forType: t)?.count ?? 0) }
if let d = pb.data(forType: .rtfd), let fw = FileWrapper(serializedRepresentation: d) {
  for (k,v) in fw.fileWrappers ?? [:] { print("file", k, v.regularFileContents?.count ?? 0); if k.hasSuffix(".rtf") { print(String(decoding: v.regularFileContents!, as: UTF8.self)) } }
}
