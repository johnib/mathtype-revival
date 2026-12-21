import AppKit
import Carbon.HIToolbox

/// A system-wide hot key through Carbon `RegisterEventHotKey`.
///
/// Why Carbon: it needs no Accessibility or Input Monitoring permission, and while it is
/// registered the key press goes to us only. While it is unregistered the key press goes to
/// the front app unchanged. `AppGatedHotKey` registers it only while Pages is in front.
/// (An `NSEvent` global monitor cannot swallow the key; a `CGEventTap` needs a permission.)
@MainActor
public final class HotKey {
    public let keyCode: UInt32
    public let modifiers: UInt32
    private let id: UInt32
    private var ref: EventHotKeyRef?
    private let handler: @MainActor () -> Void

    public var isRegistered: Bool { ref != nil }

    /// `keyCode` is a virtual key code (`kVK_*`), `modifiers` Carbon flags (`cmdKey`, ...).
    public init(keyCode: UInt32, modifiers: UInt32, handler: @escaping @MainActor () -> Void) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.handler = handler
        HotKeyCenter.shared.nextID += 1
        self.id = HotKeyCenter.shared.nextID
        HotKeyCenter.shared.installIfNeeded()
    }

    /// Registers the hot key. Throws the Carbon status on failure.
    public func register() throws {
        guard ref == nil else { return }
        var newRef: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: HotKeyCenter.signature, id: id)
        let status = RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &newRef)
        guard status == noErr, let newRef else { throw PagesBridgeError.hotKeyRegistration(status) }
        ref = newRef
        HotKeyCenter.shared.handlers[id] = { [weak self] in self?.handler() }
    }

    public func unregister() {
        guard let ref else { return }
        UnregisterEventHotKey(ref)
        self.ref = nil
        HotKeyCenter.shared.handlers[id] = nil
    }

    isolated deinit { unregister() }
}

/// One Carbon event handler for all hot keys of the process.
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()
    static let signature: OSType = 0x4D54_5256 // 'MTRV'
    var nextID: UInt32 = 0
    var handlers: [UInt32: @MainActor () -> Void] = [:]
    private var installed = false

    func installIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hkID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            guard status == noErr, hkID.signature == HotKeyCenter.signature else { return OSStatus(eventNotHandledErr) }
            let id = hkID.id
            // Carbon calls this on the main thread.
            MainActor.assumeIsolated { HotKeyCenter.shared.handlers[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

/// Registers `hotKey` only while the front app is one of `bundleIDs`.
/// It follows `NSWorkspace.didActivateApplicationNotification`.
@MainActor
public final class AppGatedHotKey {
    public let hotKey: HotKey
    public let bundleIDs: Set<String>
    private var observer: NSObjectProtocol?
    public private(set) var lastError: Error?
    /// After each update: whether the hot key is registered (Cmd+E is ours).
    public var onUpdate: (@MainActor (Bool) -> Void)?
    /// A registration failed (another app holds the keys): once until a registration works again,
    /// so the app can say so (#293).
    public var onError: (@MainActor (Error) -> Void)?

    /// Off while our editor panel has the keyboard with Pages still in front (fast insert,
    /// #144): Cmd+E there is the editor's own shortcut, not "open the editor".
    public var suspended = false {
        didSet { update(frontmost: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) }
    }

    public init(hotKey: HotKey, bundleIDs: Set<String>) {
        self.hotKey = hotKey
        self.bundleIDs = bundleIDs
    }

    public func start() {
        update(frontmost: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let id = app?.bundleIdentifier
            MainActor.assumeIsolated { self?.update(frontmost: id) }
        }
    }

    public func stop() {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
        hotKey.unregister()
    }

    /// The gate rule, a pure function.
    public nonisolated static func shouldRegister(frontmost: String?, bundleIDs: Set<String>,
                                                  suspended: Bool = false) -> Bool {
        guard !suspended, let frontmost else { return false }
        return bundleIDs.contains(frontmost)
    }

    func update(frontmost: String?) {
        if Self.shouldRegister(frontmost: frontmost, bundleIDs: bundleIDs, suspended: suspended) {
            do {
                try hotKey.register()
                lastError = nil
            } catch {
                let first = lastError == nil
                lastError = error
                if first { onError?(error) }
            }
        } else {
            hotKey.unregister()
        }
        onUpdate?(hotKey.isRegistered)
    }
}
