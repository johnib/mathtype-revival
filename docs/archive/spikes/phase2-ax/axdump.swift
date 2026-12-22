// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import ApplicationServices
// Dumps the AX tree of the front Pages window.
// Usage: swift axdump.swift [maxDepth] [filter-substring]
let args = CommandLine.arguments
let maxDepth = args.count > 1 ? Int(args[1]) ?? 12 : 12
let filter = args.count > 2 ? args[2].lowercased() : nil

func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
  var v: AnyObject?
  return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
}
func str(_ e: AXUIElement, _ a: String) -> String {
  guard let v = attr(e, a) else { return "" }
  if let s = v as? String { return s }
  if let n = v as? NSNumber { return n.stringValue }
  return ""
}
func children(_ e: AXUIElement) -> [AXUIElement] { (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }

func line(_ e: AXUIElement) -> String {
  var parts = [str(e, kAXRoleAttribute)]
  for (k, a) in [("sub", kAXSubroleAttribute), ("title", kAXTitleAttribute), ("desc", kAXDescriptionAttribute),
                 ("id", "AXIdentifier"), ("val", kAXValueAttribute), ("help", kAXHelpAttribute)] {
    let s = str(e, a); if !s.isEmpty { parts.append("\(k)=\"\(s.prefix(60))\"") }
  }
  return parts.joined(separator: " ")
}
func dump(_ e: AXUIElement, _ d: Int, _ path: String) {
  let l = line(e)
  if filter == nil || l.lowercased().contains(filter!) { print(String(repeating: "  ", count: d) + "[\(path)] " + l) }
  if d >= maxDepth { return }
  for (i, c) in children(e).enumerated() { dump(c, d + 1, path + "." + String(i)) }
}
guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Pages").first
  ?? NSWorkspace.shared.runningApplications.first(where: { $0.localizedName?.hasPrefix("Pages") == true }) else { print("Pages not running"); exit(1) }
let ax = AXUIElementCreateApplication(app.processIdentifier)
print("pid", app.processIdentifier, app.bundleIdentifier ?? "")
for (i, w) in ((attr(ax, kAXWindowsAttribute) as? [AXUIElement]) ?? []).enumerated() { dump(w, 0, "w\(i)") }
