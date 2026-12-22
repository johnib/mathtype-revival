// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import Foundation

/// Cmd+E in Pages reads the selection (Cmd+C, maybe Shift+Left) before the editor opens.
/// A second Cmd+E while that read runs is ignored: two reads would interleave their keys in
/// Pages, and the second one's clipboard snapshot would hold the first one's copy.
@MainActor
public final class EditAgainGate {
    /// The running read, if any.
    public private(set) var task: Task<Void, Never>?

    public init() {}

    /// Starts `read` unless one is running, in `flow` (the open's trace, #311: the task
    /// starts later, so the flow is passed in). Returns false when the press is ignored.
    @discardableResult
    public func start(in flow: Span? = nil, _ read: @escaping @MainActor () async -> Void) -> Bool {
        guard task == nil else { return false }
        task = Task { @MainActor [weak self] in
            await Flow.$current.withValue(flow) { await read() }
            self?.task = nil
        }
        return true
    }
}
