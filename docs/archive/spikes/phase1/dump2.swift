// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
let pb = NSPasteboard.general
for t in pb.types ?? [] where t.rawValue.contains("content-language") {
  let d = pb.data(forType: t)!
  print("==", t.rawValue, d.count, "EQTEST1:", String(decoding: d, as: UTF8.self).contains("EQTEST1"), "sameAsOrig:", d == (try! Data(contentsOf: URL(fileURLWithPath: "eq.pdf"))))
  if d.count < 2000 { print(String(decoding: d, as: UTF8.self)) }
}
