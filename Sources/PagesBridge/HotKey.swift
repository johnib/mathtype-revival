// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import EditorUI

/// A system-wide hot key through Carbon `RegisterEventHotKey`.
///
/// Why Carbon: it needs no Accessibility or Input Monitoring permission, and while it is
/// registered the key press goes to us only. While it is unregistered the key press goes to
/// the front app unchanged. `AppGatedHotKey` registers it only while Pages is in front.
/// (An `NSEvent` global monitor cannot swallow the key; a `CGEventTap` needs a permission.)
@MainActor
public final class HotKey {
    /// How long the last press waited for the main thread, in seconds.
    public internal(set) static var lastWait: TimeInterval = 0

    public let keyCode: UInt32
    public let modifiers: UInt32
    private let id: UInt32
    /// The key that is ours now, as macOS has it: a hot key has no character.
    private var registered: UInt32?
    /// By the key: what takes it off again. More than one after a change of the layout, until `dropOldKeys`.
    private var takeOff: [UInt32: @MainActor () -> Void] = [:]
    private let handler: @MainActor () -> Void

    public var isRegistered: Bool { registered != nil }

    /// `keyCode` is a virtual key code (`kVK_*`) of a U.S. keyboard; the hot key is the key that gives its letter
    /// with Cmd (`KeyLayout.commandKey`). `modifiers` Carbon flags (`cmdKey`, ...).
    public init(keyCode: UInt32, modifiers: UInt32, handler: @escaping @MainActor () -> Void) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.handler = handler
        HotKeyCenter.shared.nextID += 1
        self.id = HotKeyCenter.shared.nextID
        HotKeyCenter.shared.installIfNeeded()
    }

    /// Registers the hot key on its key in the layout in use, also when it is on another one: that one stays until
    /// `dropOldKeys`, so there is always one. Throws the Carbon status on failure; then no key is ours.
    public func register() throws {
        let code = UInt32(KeyLayout.current.commandKey(UInt16(keyCode)))
        if takeOff[code] == nil {
            do {
                takeOff[code] = try LiveSystem.input.registerHotKey(code, modifiers: modifiers, id: id)
            } catch {
                unregister()
                throw error
            }
            HotKeyCenter.shared.handlers[id] = { [weak self] in self?.handler() }
        }
        registered = code
    }

    /// Takes off the keys of the layouts before this one.
    func dropOldKeys() {
        for code in takeOff.keys where code != registered { takeOff.removeValue(forKey: code)?() }
    }

    public func unregister() {
        registered = nil
        dropOldKeys()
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
            let waited = GetCurrentEventTime() - GetEventTime(event)
            // Carbon calls this on the main thread.
            MainActor.assumeIsolated {
                HotKey.lastWait = max(0, waited)
                HotKeyCenter.shared.handlers[id]?()
            }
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

    /// Returns when no commit runs. The key of the old layout stays that long: a press of it that is on its way
    /// would go into Pages between the keys of the commit.
    public var commitIsOver: @MainActor () async -> Void = {}
    /// The rule said "register" the last time.
    private var isOurs = false

    public init(hotKey: HotKey, bundleIDs: Set<String>) {
        self.hotKey = hotKey
        self.bundleIDs = bundleIDs
    }

    public func start() {
        KeyLayout.onChange = { [weak self] in self?.layoutChanged() }
        update(frontmost: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let id = app?.bundleIdentifier
            MainActor.assumeIsolated { self?.update(frontmost: id) }
        }
    }

    /// The keyboard layout is another one: e can be on another key (#529).
    func layoutChanged() {
        guard isOurs else { return }
        register()
        Task { [weak self] in
            await self?.commitIsOver()
            self?.hotKey.dropOldKeys()
        }
    }

    public func stop() {
        KeyLayout.onChange = nil
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
        isOurs = false
        hotKey.unregister()
    }

    /// The gate rule, a pure function.
    public nonisolated static func shouldRegister(frontmost: String?, bundleIDs: Set<String>,
                                                  suspended: Bool = false) -> Bool {
        guard !suspended, let frontmost else { return false }
        return bundleIDs.contains(frontmost)
    }

    func update(frontmost: String?) {
        isOurs = Self.shouldRegister(frontmost: frontmost, bundleIDs: bundleIDs, suspended: suspended)
        if isOurs { return register() }
        hotKey.unregister()
        onUpdate?(false)
    }

    private func register() {
        do {
            try hotKey.register()
            lastError = nil
        } catch {
            let first = lastError == nil
            lastError = error
            if first { onError?(error) }
        }
        onUpdate?(hotKey.isRegistered)
    }
}
