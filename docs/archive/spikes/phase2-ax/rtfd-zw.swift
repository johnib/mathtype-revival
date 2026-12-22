// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
// Like phase1/rtfd.swift, plus a trailing U+200B so Pages leaves a text caret (not an object selection) after Cmd+V. Press Backspace after the paste to remove it.
let d = try! Data(contentsOf: URL(fileURLWithPath: "eq.pdf"))
let fw = FileWrapper(regularFileWithContents: d); fw.preferredFilename = "eq.pdf"
let att = NSTextAttachment(fileWrapper: fw)
att.bounds = CGRect(x: 0, y: -3, width: 28, height: 14)
let s = NSMutableAttributedString(attributedString: NSAttributedString(attachment: att)); s.append(NSAttributedString(string: "\u{200B}"))
if CommandLine.arguments.count > 1 { s.addAttribute(.baselineOffset, value: -3, range: NSRange(location: 0, length: s.length)) }
let rtfd = s.rtfd(from: NSRange(location: 0, length: s.length), documentAttributes: [:])!
let pb = NSPasteboard.general; pb.clearContents()
pb.setData(rtfd, forType: .rtfd); pb.setData(d, forType: .pdf)
print("ok rtfd", rtfd.count)
