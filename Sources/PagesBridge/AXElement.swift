// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import ApplicationServices
import Foundation

/// Thin wrapper over `AXUIElement` with typed errors and polling.
public struct AXElement: @unchecked Sendable {
    public let ref: AXUIElement

    public init(_ ref: AXUIElement) { self.ref = ref }

    public static func application(pid: pid_t, messagingTimeout: Float = 2.0) -> AXElement {
        let e = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(e, messagingTimeout)
        return AXElement(e)
    }

    /// The app answers Accessibility now. Asked off the main thread: a busy app takes the whole
    /// timeout.
    static func appAnswers(_ pid: pid_t) async -> Bool {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async {
                let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
                done.resume(returning: app.element(kAXMenuBarAttribute) != nil)
            }
        }
    }

    public func value(_ attribute: String) -> AnyObject? { read(attribute).value }

    /// With the reason when there is no value.
    func read(_ attribute: String) -> (value: AnyObject?, error: AXError) {
        var v: AnyObject?
        let r = AXUIElementCopyAttributeValue(ref, attribute as CFString, &v)
        return (r == .success ? v : nil, r)
    }

    public func string(_ attribute: String) -> String {
        switch value(attribute) {
        case let s as String: s
        case let n as NSNumber: n.stringValue
        default: ""
        }
    }

    public func element(_ attribute: String) -> AXElement? {
        guard let v = value(attribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return AXElement(v as! AXUIElement) // swiftlint:disable:this force_cast
    }

    public var children: [AXElement] {
        ((value(kAXChildrenAttribute) as? [AXUIElement]) ?? []).map(AXElement.init)
    }

    public var role: String { string(kAXRoleAttribute) }

    /// Position and size in screen coordinates, or nil.
    public var frame: CGRect? {
        guard let p = value(kAXPositionAttribute), let z = value(kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(z) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        // swiftlint:disable:next force_cast
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(z as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    /// Depth-first search.
    public func find(maxDepth: Int = 25, _ match: (AXElement) -> Bool) -> AXElement? {
        if match(self) { return self }
        guard maxDepth > 0 else { return nil }
        for c in children { if let r = c.find(maxDepth: maxDepth - 1, match) { return r } }
        return nil
    }

    public func perform(_ action: AXAction, _ step: AXStep) throws {
        let r = AXUIElementPerformAction(ref, action.rawValue as CFString)
        guard r == .success else { throw PagesBridgeError.axCall(.perform(action), step, r) }
    }

    public func set(_ attribute: AXSettable, _ value: CFTypeRef, _ step: AXStep) throws {
        let r = AXUIElementSetAttributeValue(ref, attribute.rawValue as CFString, value)
        guard r == .success else { throw PagesBridgeError.axCall(.set(attribute), step, r) }
    }

    /// Polls `f` until it returns a value (UI updates after AXPress are async).
    public static func wait<T>(_ step: AXStep, timeout: TimeInterval, interval: TimeInterval = 0.02,
                               _ f: () -> T?) throws -> T {
        var time = FreeTime()
        let end = time.now + .seconds(timeout)
        while true {
            if let v = f() { return v }
            guard time.now < end else { throw PagesBridgeError.axTimeout(step) }
            time.block(.seconds(interval))
        }
    }
}
