import AppKit
import SwiftUI

/// Hands the hosting `NSWindow` to SwiftUI once the view is in a window, and reports
/// resizes of that window.
struct WindowReader: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow?) -> Void
    var onResize: (@MainActor (NSWindow) -> Void)?

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onWindow = onWindow
        view.onResize = onResize
        return view
    }

    func updateNSView(_ nsView: ReaderView, context: Context) {
        nsView.onWindow = onWindow
        nsView.onResize = onResize
        DispatchQueue.main.async { [weak nsView] in
            guard let nsView else { return }
            nsView.onWindow?(nsView.window)
        }
    }

    /// Reports every time it moves into or out of a window, and when that window resizes.
    final class ReaderView: NSView {
        var onWindow: (@MainActor (NSWindow?) -> Void)?
        var onResize: (@MainActor (NSWindow) -> Void)?
        private var tokens: [any NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            for token in tokens {
                NotificationCenter.default.removeObserver(token)
            }
            tokens = []
            if let window {
                let handler: (Notification) -> Void = { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window = self.window else { return }
                        self.onResize?(window)
                    }
                }
                for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification] {
                    tokens.append(
                        NotificationCenter.default.addObserver(
                            forName: name, object: window, queue: .main, using: handler))
                }
            }
            onWindow?(window)
        }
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
