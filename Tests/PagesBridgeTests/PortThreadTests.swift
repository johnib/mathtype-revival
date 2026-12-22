// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreFoundation
import Foundation
import Testing
@testable import PagesBridge

/// A port with messages of the test in place of the events that macOS sends to an event tap.
private final class TestPort: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [mach_msg_id_t] = []
    var got: [mach_msg_id_t] { lock.withLock { ids } }
    /// The work on the first message has begun.
    let begun = DispatchSemaphore(value: 0)
    /// It goes on.
    let goOn = DispatchSemaphore(value: 0)
    let closed = DispatchSemaphore(value: 0)

    func make() -> CFMachPort? {
        var context = CFMachPortContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil,
                                        copyDescription: nil)
        let port = CFMachPortCreate(nil, { _, message, _, info in
            guard let message, let info else { return }
            let me = Unmanaged<TestPort>.fromOpaque(info).takeUnretainedValue()
            me.work(on: message.load(as: mach_msg_header_t.self).msgh_id)
        }, &context, nil)
        CFMachPortSetInvalidationCallBack(port) { _, info in
            guard let info else { return }
            Unmanaged<TestPort>.fromOpaque(info).takeUnretainedValue().closed.signal()
        }
        return port
    }

    private func work(on id: mach_msg_id_t) {
        if id == 1 {
            begun.signal()
            goOn.wait()
        }
        lock.withLock { ids.append(id) }
    }

    static func send(_ id: mach_msg_id_t, to port: CFMachPort) -> kern_return_t {
        var header = mach_msg_header_t()
        header.msgh_bits = mach_msg_bits_t(MACH_MSG_TYPE_MAKE_SEND)
        header.msgh_size = mach_msg_size_t(MemoryLayout<mach_msg_header_t>.size)
        header.msgh_remote_port = CFMachPortGetPort(port)
        header.msgh_id = id
        return mach_msg(&header, MACH_SEND_MSG, header.msgh_size, 0, 0, 0, 0)
    }
}

/// #477: a key that macOS has sent to the event tap when the hold ends. The thread works on the first one,
/// and the others wait: after the stop it handles them all, and then closes the port.
@Test func aStopLosesNothingThatWaits() throws {
    let test = TestPort()
    let thread = try #require(PortThread { test.make() })
    for id in 1...4 as ClosedRange<mach_msg_id_t> { #expect(TestPort.send(id, to: thread.port) == KERN_SUCCESS) }
    test.begun.wait()
    thread.stop()
    test.goOn.signal()
    test.closed.wait()
    #expect(test.got == [1, 2, 3, 4])
}

/// A stop directly after the start, when the thread may not be in its loop yet: it ends.
@Test func aStopAtOnceEndsTheThread() throws {
    let all = try (1...50).map { _ in
        let test = TestPort()
        let thread = try #require(PortThread { test.make() })
        thread.stop()
        return (test, thread)
    }
    for (test, thread) in all {
        test.closed.wait()
        #expect(!CFMachPortIsValid(thread.port))
    }
}

@Test func withNoPortThereIsNoThread() {
    #expect(PortThread { nil } == nil)
}
