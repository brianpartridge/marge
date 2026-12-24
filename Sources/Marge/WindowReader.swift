import AppKit
import SwiftUI

/// Hands the hosting `NSWindow` to SwiftUI once the view is in a window, and reports
/// resizes of that window.
/// What kind of resize a window reported.
enum ResizePhase {
    /// The user is dragging an edge.
    case live
    /// The user let go of the edge.
    case ended
    /// Code resized the window.
    case programmatic
}

struct WindowReader: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow?) -> Void
    var onResize: (@MainActor (NSWindow, ResizePhase) -> Void)?
    /// Reports when the window comes on screen or leaves it, by its identity.
    var onVisibility: (@MainActor (ObjectIdentifier, Bool) -> Void)?

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onWindow = onWindow
        view.onResize = onResize
        view.onVisibility = onVisibility
        return view
    }

    func updateNSView(_ nsView: ReaderView, context: Context) {
        nsView.onWindow = onWindow
        nsView.onResize = onResize
        nsView.onVisibility = onVisibility
        DispatchQueue.main.async { [weak nsView] in
            guard let nsView else { return }
            nsView.onWindow?(nsView.window)
        }
    }

    /// Reports every time it moves into or out of a window, and when that window resizes.
    final class ReaderView: NSView {
        var onWindow: (@MainActor (NSWindow?) -> Void)?
        var onResize: (@MainActor (NSWindow, ResizePhase) -> Void)?
        var onVisibility: (@MainActor (ObjectIdentifier, Bool) -> Void)?
        private var tokens: [any NSObjectProtocol] = []
        /// The window last reported as visible, so leaving it reports hidden.
        private var visibleWindow: ObjectIdentifier?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            for token in tokens {
                NotificationCenter.default.removeObserver(token)
            }
            tokens = []
            if let visibleWindow, visibleWindow != window.map(ObjectIdentifier.init) {
                self.visibleWindow = nil
                onVisibility?(visibleWindow, false)
            }
            if let window {
                tokens.append(
                    NotificationCenter.default.addObserver(
                        forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
                    ) { @Sendable [weak self] _ in
                        MainActor.assumeIsolated { self?.reportVisibility() }
                    })
                reportVisibility()
                let handler: (Notification) -> Void = { [weak self] notification in
                    MainActor.assumeIsolated {
                        guard let self, let window = self.window else { return }
                        let phase: ResizePhase
                        if notification.name == NSWindow.didEndLiveResizeNotification {
                            phase = .ended
                        } else {
                            phase = window.inLiveResize ? .live : .programmatic
                        }
                        self.onResize?(window, phase)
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

        private func reportVisibility() {
            guard let window else { return }
            let id = ObjectIdentifier(window)
            let visible = window.occlusionState.contains(.visible)
            MenuDebug.log(
                "visibility: \(type(of: window)) visible=\(visible) onScreen=\(window.isVisible)"
                    + " tracked=\(visibleWindow == id)")
            guard visible != (visibleWindow == id) else { return }
            visibleWindow = visible ? id : nil
            onVisibility?(id, visible)
        }
    }
}

enum MenuDebug {
    /// `MARGE_DEBUG=1` prints panel geometry to stdout.
    static let enabled = ProcessInfo.processInfo.environment["MARGE_DEBUG"] == "1"

    /// `MARGE_TOOLTIP=<prefix>` shows the first tooltip whose text starts with the prefix.
    /// Used by `--snapshot` to render a tooltip without a pointer.
    static let forcedTooltip = ProcessInfo.processInfo.environment["MARGE_TOOLTIP"]

    /// True when `MARGE_TOOLTIP` asks for this tooltip.
    static func forcesTooltip(_ text: String) -> Bool {
        forcedTooltip.map { text.hasPrefix($0) } ?? false
    }

    private static let launch = Date.now

    /// Prints `message` with the seconds since launch, so a scripted run reads as a timeline.
    static func log(_ message: @autoclosure () -> String) {
        if enabled {
            let elapsed = String(format: "%.2f", Date.now.timeIntervalSince(launch))
            print("Marge +\(elapsed): \(message())")
            fflush(stdout)
        }
    }
}
