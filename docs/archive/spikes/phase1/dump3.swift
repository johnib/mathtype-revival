// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
let pb = NSPasteboard.general
for t in pb.types ?? [] {
  let d = pb.data(forType: t) ?? Data()
  print("==", t.rawValue, d.count)
  if t.rawValue.contains("canvas") || t.rawValue.contains("text") && d.count < 6000 { print(String(decoding: d, as: UTF8.self).prefix(3000)) }
  if t.rawValue == "com.apple.flat-rtfd", let fw = FileWrapper(serializedRepresentation: d) { for (k,v) in fw.fileWrappers ?? [:] where k.hasSuffix(".rtf") { print(String(decoding: v.regularFileContents!, as: UTF8.self)) } }
}
