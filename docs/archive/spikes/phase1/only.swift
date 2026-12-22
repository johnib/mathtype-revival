// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
let pb = NSPasteboard.general
let d = pb.data(forType: .rtfd)!; pb.clearContents(); pb.setData(d, forType: .rtfd); print("rtfd only", d.count)
