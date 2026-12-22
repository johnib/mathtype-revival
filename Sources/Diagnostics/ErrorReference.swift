// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

// What a user can quote from an alert (#321): the error's frozen number and the first 8 hex
// characters of the failed flow's trace ID. The owner finds the trace in Honeycomb, or its
// lines in the local diagnostics file (it has the full trace ID), with it.

public enum ErrorReference {
    /// "Error MTR-401 · Reference 7f3a9c21", or "Error MTR-401" without a trace.
    public static func line(code: DiagCode, trace: TraceID?) -> String {
        guard let trace else { return "Error \(code.reference)" }
        return "Error \(code.reference) · Reference \(trace.short)"
    }
}

/// What the user did with an alert.
public enum AlertAction: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case ok
    case showPages = "show_pages"
    case openSettings = "open_settings"
    case cancel
}

/// The build: a debug build (Insert Test Equation is there) or a release build (#283).
public enum BuildChannel: String, CaseIterable, Sendable, TelemetryToken, DiagToken {
    case debug, release

    public static var current: BuildChannel {
        #if DEBUG
        .debug
        #else
        .release
        #endif
    }
}
