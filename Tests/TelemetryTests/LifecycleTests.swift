// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import Diagnostics

// #318: lifecycle, permission, hot key and error events, with an injected clock and store.

/// The events a `Lifecycle` recorded, in order.
private final class Recorded: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [(TelemetryEvent, [TelemetryAttribute: TelemetryValue])] = []
    func add(_ e: TelemetryEvent, _ a: [TelemetryAttribute: TelemetryValue]) { lock.withLock { items.append((e, a)) } }
    var events: [TelemetryEvent] { lock.withLock { items.map(\.0) } }
    var all: [(TelemetryEvent, [TelemetryAttribute: TelemetryValue])] { lock.withLock { items } }
}

/// A settable clock.
private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var t = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 08:00 UTC
    var now: Date { lock.withLock { t } }
    func advance(_ seconds: TimeInterval) { lock.withLock { t += seconds } }
}

private func rig() -> (Lifecycle, Recorded, Clock, UserDefaults) {
    let d = testDefaults("lifecycle")
    let r = Recorded(), c = Clock()
    return (Lifecycle(defaults: d, now: { c.now }, record: { r.add($0, $1) }), r, c, d)
}

@Test(.ownDefaults) func aFirstLaunchIsAnInstallALaunchAndAnActiveDay() {
    let (l, r, _, _) = rig()
    l.launch(version: "0.2.0", launchMs: 420, axGranted: true, hotkeyOK: true, fastInsert: false)
    #expect(r.events == [.appInstall, .appLaunch, .permissionAX, .appActiveDay])
    let launch = r.all[1].1
    #expect(launch[.launchMs] == .int(420))
    #expect(launch[.axGranted] == .bool(true))
    #expect(launch[.hotkeyOK] == .bool(true))
    #expect(launch[.fastInsert] == .bool(false))
    #expect(r.all[2].1 == [.axChange: .token(AXChange.launchState), .axGranted: .bool(true)])
}

@Test(.ownDefaults) func anUpdateFrom010SaysTheVersionItCameFrom() {
    let (l, r, c, d) = rig()
    d.set("0.1.0", forKey: Lifecycle.lastVersionKey)
    d.set(Lifecycle.utcDay(c.now), forKey: Lifecycle.lastActiveDayKey) // already active today
    l.launch(version: "0.2.0", launchMs: 300, axGranted: true, hotkeyOK: true, fastInsert: true)
    #expect(r.events == [.appUpdate, .appLaunch, .permissionAX])
    #expect(r.all[0].1 == [.updateFromVersion: .version(AppVersion(major: 0, minor: 1, patch: 0))])
    // The same version again: no update, no install.
    l.launch(version: "0.2.0", launchMs: 300, axGranted: true, hotkeyOK: true, fastInsert: true)
    #expect(r.events.filter { $0 == .appUpdate || $0 == .appInstall }.count == 1)
}

@Test(.ownDefaults) func aLaunchWithoutAccessibilitySaysSo() {
    let (l, r, _, d) = rig()
    d.set("0.2.0", forKey: Lifecycle.lastVersionKey)
    l.launch(version: "0.2.0", launchMs: 300, axGranted: false, hotkeyOK: true, fastInsert: false)
    #expect(r.events == [.appLaunch, .permissionAX, .appActiveDay])
    #expect(r.all[0].1[.axGranted] == .bool(false))
    #expect(r.all[1].1 == [.axChange: .token(AXChange.launchState), .axGranted: .bool(false)])
}

/// A menu-bar app runs for days: a 3-day run gives 3 active days, one per UTC day.
@Test(.ownDefaults) func aThreeDayRunHasThreeActiveDays() {
    let (l, r, c, d) = rig()
    d.set("0.2.0", forKey: Lifecycle.lastVersionKey)
    l.launch(version: "0.2.0", launchMs: 300, axGranted: true, hotkeyOK: true, fastInsert: false)
    for _ in 0..<(3 * 24) { // the app's hourly check
        c.advance(3_600)
        l.activeDay()
    }
    #expect(r.events.filter { $0 == .appActiveDay }.count == 4) // the launch day and 3 more
    let (l2, r2, c2, d2) = rig()
    d2.set("0.2.0", forKey: Lifecycle.lastVersionKey)
    l2.launch(version: "0.2.0", launchMs: 300, axGranted: true, hotkeyOK: true, fastInsert: false)
    for _ in 0..<(2 * 24 + 15) { c2.advance(3_600); l2.activeDay() } // 08:00 day 1 to 23:00 day 3
    #expect(r2.events.filter { $0 == .appActiveDay }.count == 3)
}

@Test(.ownDefaults) func theSameErrorTwiceOnOneDayIsSentOnce() {
    let (l, r, c, _) = rig()
    l.error(.eventTapUnavailable, source: .keyhold, severity: .fault)
    l.error(.eventTapUnavailable, source: .keyhold, severity: .fault)
    #expect(r.events == [.error])
    let a = r.all[0].1
    #expect(a == [.errorType: .token(DiagCode.eventTapUnavailable), .errorCode: .token(DiagCode.eventTapUnavailable),
                  .errorNumber: .int(103), .errorSource: .token(ErrorSource.keyhold), .severity: .token(Severity.fault)])
    // Another source is another entry; the next UTC day sends it again.
    l.error(.eventTapUnavailable, source: .app)
    c.advance(86_400)
    l.error(.eventTapUnavailable, source: .keyhold)
    #expect(r.events == [.error, .error, .error])
}

@Test(.ownDefaults) func theErrorLimiterKeepsAtMost100Entries() {
    let (l, _, c, d) = rig()
    for i in 0..<130 {
        c.advance(86_400 * Double(i % 2)) // a few days
        l.error(DiagCode.allCases[i % DiagCode.allCases.count], source: ErrorSource.allCases[i % ErrorSource.allCases.count])
    }
    let days = d.dictionary(forKey: Lifecycle.errorLimiterKey) as? [String: String] ?? [:]
    #expect(!days.isEmpty)
    #expect(days.count <= Lifecycle.limiterCap)
}

/// The Accessibility path: alert shown, Settings opened, then granted later (in order).
@Test(.ownDefaults) func theAccessibilityPathIsAlertThenSettingsThenGrantedLater() {
    let (l, r, c, d) = rig()
    d.set("0.2.0", forKey: Lifecycle.lastVersionKey)
    l.launch(version: "0.2.0", launchMs: 300, axGranted: false, hotkeyOK: true, fastInsert: false)
    c.advance(60)
    l.axAlertShown(trigger: .hotkey)
    l.axSettingsOpened()
    l.axChecked(granted: false) // still off at the next activation
    c.advance(4 * 60)
    l.axChecked(granted: true)
    l.axChecked(granted: true) // once only
    let ax = r.all.filter { $0.0 == .permissionAX }.map(\.1)
    #expect(ax.map { $0[.axChange] } == [.token(AXChange.launchState), .token(AXChange.alertShown),
                                         .token(AXChange.settingsOpened), .token(AXChange.grantedLater)])
    #expect(ax[1][.axTrigger] == .token(AXTrigger.hotkey))
    #expect(ax[3][.axGrantedAfter] == .token(MinutesBucket.under30)) // 5 minutes after it was first missing (launch)
}

@Test(.ownDefaults) func minuteBucketsHaveTheirEdges() {
    #expect(MinutesBucket(minutes: 0.5) == .under1)
    #expect(MinutesBucket(minutes: 4.9) == .under5)
    #expect(MinutesBucket(minutes: 5) == .under30)
    #expect(MinutesBucket(minutes: 200) == .over120)
}

@Test(.ownDefaults) func hotKeyAndTapFailuresAreEventsAndRateLimitedErrors() {
    let (l, r, _, _) = rig()
    l.hotkeyRegisterFailed(osStatus: -9878)
    l.hotkeyRegisterFailed(osStatus: -9878)
    l.tapUnavailable()
    #expect(r.events == [.hotkeyRegisterFailed, .error, .hotkeyRegisterFailed, .keyholdTapUnavailable, .error])
    #expect(r.all[0].1 == [.osStatus: .int(-9878)])
}
