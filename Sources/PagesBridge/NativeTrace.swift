// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import ApplicationServices
import Diagnostics

public extension Span {
    /// The Accessibility step that failed, and its AXError, of a native insert or a test
    /// insert (#321): tokens and numbers only.
    func setFailedAXStep(of error: Error) {
        guard let e = error as? PagesBridgeError else { return }
        switch e {
        case .axElementNotFound(let s), .axTimeout(let s):
            set(.axStep, .token(s))
        case .axCall(_, let s, let a):
            set(.axStep, .token(s))
            set(.axError, .int(Int(a.rawValue)))
        default:
            break
        }
    }
}
