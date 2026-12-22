// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
import EditorUI
import PagesBridge

MainActor.assumeIsolated {
    // scripts/bundle.sh: write the app icon from the master SVG (#374), else from the
    // code-drawn one (#279), then stop.
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--write-iconset"), i + 1 < args.count {
        let source = args.firstIndex(of: "--icon-source").flatMap { $0 + 1 < args.count ? URL(fileURLWithPath: args[$0 + 1]) : nil }
        if let source, AppIconWriter.master(at: source) == nil {
            // bundle.sh stops on the exit code: a master that is there must be used.
            Diag.log(.app, .error, "cannot read the icon master")
            exit(1)
        }
        do {
            try AppIconWriter.writeIconset(to: URL(fileURLWithPath: args[i + 1]), source: source)
            exit(0)
        } catch {
            Diag.log(.app, .error, "cannot write the iconset: \(error)")
            exit(1)
        }
    }
    // The real keyboard, Cmd+E and clipboard: before the delegate, which makes the key hold.
    LiveSystem.turnOn()
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
