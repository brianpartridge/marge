import AppKit
import SwiftUI

/// A floating, movable panel that shows the menu content detached from the menu bar.
///
/// The panel floats above other windows, joins every Space, never takes focus from
/// the app in front, and remembers its position between launches.
@MainActor
final class FloatingPanelController: NSObject, NSWindowDelegate {
    static let frameName = "MargeFloatingPanel"

    private var panel: NSPanel?
    private var mouseMonitor: Any?
    private var screenToken: (any NSObjectProtocol)?
    private var frameAtMouseDown: NSRect?
    /// Called after the user closes the panel.
    var onClose: (() -> Void)?
    /// Called when the user drops the panel against the menu bar.
    var onDock: (() -> Void)?

    var isShown: Bool { panel?.isVisible ?? false }

    var frame: NSRect? { panel?.frame }

    /// Shows the panel. `frame` places it there instead of at its remembered position.
    func show<Content: View>(_ content: Content, at frame: NSRect? = nil) {
        if let panel {
            if let frame {
                panel.setFrame(frame, display: true)
            }
            panel.orderFrontRegardless()
            return
        }

        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = [.intrinsicContentSize]

        let panel = makePanel(contentSize: hosting.fittingSize)
        panel.contentView = hosting

        // Setting the autosave name restores the saved frame, so set it first and
        // place the panel afterwards when a frame is given.
        let hasSavedFrame = panel.setFrameUsingName(Self.frameName)
        panel.setFrameAutosaveName(Self.frameName)
        if let frame {
            panel.setFrame(frame, display: false)
        } else if !hasSavedFrame {
            panel.center()
        }
        ensureOnScreen(panel)
        panel.orderFrontRegardless()
        self.panel = panel
        installDockMonitor()
        screenToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel else { return }
                self.ensureOnScreen(panel)
            }
        }

        // The first SwiftUI layout lands after this run loop turn. Fit once more then.
        DispatchQueue.main.async { [weak self] in
            self?.fit()
        }
        MenuDebug.log("panel shown at \(panel.frame) level=\(panel.level.rawValue)")

        // Debug aid: `MARGE_PANEL_SNAPSHOT=<path.png>` writes the panel content after it settles.
        if let path = ProcessInfo.processInfo.environment["MARGE_PANEL_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let panel = self?.panel, let content = panel.contentView else { return }
                if RenderPreview.writePNG(of: content, to: path) {
                    MenuDebug.log("panel snapshot \(path) frame=\(panel.frame) visible=\(panel.isVisible)")
                }
            }
        }
    }

    func close() {
        panel?.close()
    }

    /// Same chrome as the pop-down: no frame, no title bar, a shadow around the
    /// rounded background that `MenuView` draws itself.
    private func makePanel(contentSize: NSSize) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "Marge"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        return panel
    }

    /// Moves the panel onto a screen when a display change left it off every screen.
    private func ensureOnScreen(_ panel: NSWindow) {
        let visible = NSScreen.screens.map(\.visibleFrame)
        let frame = panel.frame
        let onScreen = visible.contains { $0.intersects(frame.insetBy(dx: 40, dy: 40)) }
        guard !onScreen, let target = NSScreen.main?.visibleFrame ?? visible.first else { return }
        var next = frame
        next.origin.x = min(max(target.minX, frame.minX), target.maxX - frame.width)
        next.origin.y = min(max(target.minY, frame.minY), target.maxY - frame.height)
        MenuDebug.log("panel moved on screen: \(frame) -> \(next)")
        panel.setFrame(next, display: true)
    }

    /// Slides the panel to `frame`, then calls `completion`.
    func animate(to frame: NSRect, completion: @escaping @MainActor () -> Void) {
        guard let panel else {
            completion()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(frame, display: true)
        } completionHandler: {
            Task { @MainActor in completion() }
        }
    }

    /// Watches drags of the panel. A drop with the top edge against the menu bar docks it.
    private func installDockMonitor() {
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            guard let self, let panel = self.panel, event.window === panel else { return event }
            switch event.type {
            case .leftMouseDown:
                self.frameAtMouseDown = panel.frame
            case .leftMouseUp:
                let moved = self.frameAtMouseDown.map { $0.origin != panel.frame.origin } ?? false
                self.frameAtMouseDown = nil
                if moved, WindowDocking.isAgainstMenuBar(panel.frame, on: panel.screen) {
                    DispatchQueue.main.async { self.onDock?() }
                }
            default:
                break
            }
            return event
        }
    }

    private func removeDockMonitor() {
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
        }
        mouseMonitor = nil
    }

    /// Resizes the panel to its content, keeping the top-left corner in place.
    func fit() {
        guard let panel, let content = panel.contentView else { return }
        Self.fit(window: panel, to: content.fittingSize)
    }

    static func fit(window: NSWindow, to size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let current = window.contentRect(forFrameRect: window.frame)
        guard abs(current.height - size.height) > 0.5 || abs(current.width - size.width) > 0.5 else { return }
        var next = current
        next.origin.y = current.maxY - size.height
        next.size = size
        window.setFrame(window.frameRect(forContentRect: next), display: true, animate: true)
    }

    func windowWillClose(_ notification: Notification) {
        removeDockMonitor()
        if let screenToken {
            NotificationCenter.default.removeObserver(screenToken)
        }
        screenToken = nil
        panel = nil
        onClose?()
    }
}
