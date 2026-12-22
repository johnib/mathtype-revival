// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import ApplicationServices
// Sets Baseline Shift on the current text selection in the front Pages document,
// through the Accessibility API only (no screen clicks, no key events).
// Usage: swift baseline.swift <shift-pt>      e.g. swift baseline.swift -3
// Precondition: the picture character is selected as TEXT (Format inspector shows the "Text" tab).
// Element lookup uses English help strings / labels (AXIdentifier values are "_NS:nn", not stable).

let t0 = DispatchTime.now()
func ms() -> String { String(format: "%.0f ms", Double(DispatchTime.now().uptimeNanoseconds - t0.uptimeNanoseconds) / 1e6) }
func fail(_ m: String) -> Never { FileHandle.standardError.write("error: \(m) [\(ms())]\n".data(using: .utf8)!); exit(1) }

guard CommandLine.arguments.count > 1, let shift = Double(CommandLine.arguments[1]) else { fail("usage: baseline.swift <shift-pt>") }
guard AXIsProcessTrusted() else { fail("no Accessibility permission for this process") }
guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Pages").first else { fail("Pages not running") }
let ax = AXUIElementCreateApplication(app.processIdentifier)
AXUIElementSetMessagingTimeout(ax, 2.0)

func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
  var v: AnyObject?
  return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
}
func s(_ e: AXUIElement, _ a: String) -> String {
  if let v = attr(e, a) as? String { return v }
  if let n = attr(e, a) as? NSNumber { return n.stringValue }
  return ""
}
func kids(_ e: AXUIElement) -> [AXUIElement] { (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
func find(_ e: AXUIElement, depth: Int = 0, _ p: (AXUIElement) -> Bool) -> AXUIElement? {
  if p(e) { return e }
  if depth > 25 { return nil }
  for c in kids(e) { if let r = find(c, depth: depth + 1, p) { return r } }
  return nil
}
func press(_ e: AXUIElement, _ what: String) {
  let r = AXUIElementPerformAction(e, kAXPressAction as CFString)
  if r != .success { fail("AXPress \(what) -> \(r.rawValue)") }
}
// Poll for an element (UI updates are async after AXPress).
func wait(_ what: String, timeout: Double = 2.0, _ f: () -> AXUIElement?) -> AXUIElement {
  let end = Date().addingTimeInterval(timeout)
  repeat { if let e = f() { return e }; usleep(20_000) } while Date() < end
  fail("timeout waiting for \(what)")
}
func role(_ e: AXUIElement) -> String { s(e, kAXRoleAttribute) }
func isSeg(_ e: AXUIElement, _ desc: String) -> Bool { role(e) == "AXRadioButton" && s(e, kAXDescriptionAttribute) == desc }

guard let win = (attr(ax, kAXMainWindowAttribute) ?? attr(ax, kAXFocusedWindowAttribute)) as! AXUIElement? else { fail("no Pages window") }
let more = "Show more text options."

// 1. Format inspector visible? Toolbar > AXGroup > AXRadioButton desc="Format".
func moreButton() -> AXUIElement? { find(win) { role($0) == "AXButton" && s($0, kAXHelpAttribute) == more } }
if find(win, { isSeg($0, "Text") }) == nil {
  if let fmt = find(win, { isSeg($0, "Format") }) {
    if s(fmt, kAXValueAttribute) != "1" { press(fmt, "toolbar Format") }
  } else {
    // Toolbar hidden: menu bar View > Inspector > Format.
    guard let bar = attr(ax, kAXMenuBarAttribute) as! AXUIElement?,
          let view = kids(bar).first(where: { s($0, kAXTitleAttribute) == "View" }),
          let insp = find(view, { s($0, kAXTitleAttribute) == "Inspector" }),
          let item = find(insp, { role($0) == "AXMenuItem" && s($0, kAXTitleAttribute) == "Format" })
    else { fail("Format inspector not found (toolbar or View > Inspector > Format)") }
    press(item, "View > Inspector > Format")
  }
}
// 2. Text tab (only present when the selection is text, not an object).
let textTab = wait("Format > Text tab (is the picture selected as text, not as an object?)") { find(win) { isSeg($0, "Text") } }
if s(textTab, kAXValueAttribute) != "1" { press(textTab, "Text tab") }
// 3. Style sub-tab (Style / Layout / More).
if moreButton() == nil, let style = find(win, { isSeg($0, "Style") }) { press(style, "Style sub-tab") }
// 4. Font gear button -> "More Text Options" popover.
let gear = wait("More Text Options button") { moreButton() }
func popover() -> AXUIElement? { find(win) { role($0) == "AXPopover" && find($0) { s($0, kAXValueAttribute) == "More Text Options" } != nil } }
if popover() == nil { press(gear, "More Text Options button") }
let pop = wait("More Text Options popover") { popover() }
// 5. Baseline Shift text field: the AXTextField after the "Baseline Shift" label.
let pk = kids(pop)
guard let li = pk.firstIndex(where: { role($0) == "AXStaticText" && s($0, kAXValueAttribute) == "Baseline Shift" }),
      let field = pk[(li + 1)...].first(where: { role($0) == "AXTextField" })
else { fail("Baseline Shift field not found") }
let before = s(field, kAXValueAttribute)
let text = (shift == shift.rounded() ? String(Int(shift)) : String(shift)) + " pt"
AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
var r = AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString)
if r != .success { fail("set AXValue -> \(r.rawValue)") }
r = AXUIElementPerformAction(field, kAXConfirmAction as CFString)
if r != .success { fail("AXConfirm -> \(r.rawValue)") }
usleep(50_000)
let after = s(field, kAXValueAttribute)
// 6. Close the popover: AXCancel on it, else press the gear button again.
if AXUIElementPerformAction(pop, kAXCancelAction as CFString) != .success { press(gear, "More Text Options button (close)") }
_ = wait("popover to close", timeout: 1.0) { popover() == nil ? win : nil }
print("baseline shift: \(before) -> \(after) [\(ms())]")
if after.replacingOccurrences(of: "−", with: "-") != text { fail("field reads \(after), expected \(text)") }
