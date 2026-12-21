import AppKit
import Diagnostics
import EditorUI

MainActor.assumeIsolated {
    // scripts/bundle.sh: write the app icon from the code-drawn one, then stop (#279).
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--write-iconset"), i + 1 < args.count {
        do {
            try AppIconWriter.writeIconset(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        } catch {
            Diag.log(.app, .error, "cannot write the iconset: \(error)")
            exit(1)
        }
    }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
