import AppKit
import SwiftUI

/// Hands the hosting `NSWindow` to SwiftUI once the view is in a window.
struct WindowReader: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { onWindow(view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { onWindow(nsView.window) }
    }
}

enum MenuDebug {
    /// `MARGE_DEBUG=1` prints panel geometry to stdout.
    static let enabled = ProcessInfo.processInfo.environment["MARGE_DEBUG"] == "1"

    /// `MARGE_TOOLTIP=<prefix>` shows the first tooltip whose text starts with the prefix.
    /// Used by `--snapshot` to render a tooltip without a pointer.
    static let forcedTooltip = ProcessInfo.processInfo.environment["MARGE_TOOLTIP"]

    static func log(_ message: @autoclosure () -> String) {
        if enabled {
            print("Marge: \(message())")
            fflush(stdout)
        }
    }
}
