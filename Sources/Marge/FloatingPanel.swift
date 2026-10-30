import AppKit
import SwiftUI

/// A floating, movable panel that shows the menu content detached from the menu bar.
///
/// The panel floats above other windows, joins every Space, never takes focus from
/// the app in front, and remembers its position between launches.
@MainActor
final class FloatingPanelController: NSObject, NSWindowDelegate {
    static let frameKey = "window.panelFrame"

    /// The frame from the last run, if any.
    static var savedFrame: NSRect? {
        guard let stored = UserDefaults.standard.string(forKey: frameKey) else { return nil }
        let rect = NSRectFromString(stored)
        return rect.isEmpty ? nil : rect
    }

    private func saveFrame() {
        guard let panel else { return }
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: Self.frameKey)
    }

    private var panel: NSPanel?
    private var hosting: NSView?
    private var mouseMonitor: Any?
    private var screenToken: (any NSObjectProtocol)?
    private var frameTokens: [any NSObjectProtocol] = []
    private var frameAtMouseDown: NSRect?
    /// Called after the user closes the panel.
    var onClose: (() -> Void)?
    /// Called when the user drops the panel against the menu bar.
    var onDock: (() -> Void)?

    var isShown: Bool { panel?.isVisible ?? false }

    var frame: NSRect? { panel?.frame }

    /// The panel window, for tests.
    var window: NSWindow? { panel }

    /// Shows the panel. `frame` places it there instead of at its remembered position.
    func show<Content: View>(_ content: Content, at frame: NSRect? = nil) {
        if let panel {
            if let frame {
                panel.setFrame(frame, display: true)
            }
            panel.orderFrontRegardless()
            return
        }

        // The hosting view reports no intrinsic size, so neither it nor Auto Layout
        // ever resizes the window. `MenuView` measures its ideal size and calls
        // `fit(to:)`, which resizes anchored at the top.
        let hosting = PanelHostingView(rootView: content)
        hosting.sizingOptions = []
        self.hosting = hosting

        let size = frame?.size ?? Self.savedFrame?.size ?? NSSize(width: 460, height: 400)
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        let panel = makePanel(contentSize: size)
        panel.contentView = container

        // The frame is saved by hand. AppKit's frame autosave restores the saved
        // frame lazily on the first show, which overrode the drop frame.
        if let frame {
            panel.setFrame(frame, display: false)
        } else if let saved = Self.savedFrame {
            panel.setFrame(saved, display: false)
        } else {
            panel.center()
        }
        ensureOnScreen(panel)
        panel.orderFrontRegardless()
        self.panel = panel
        installDockMonitor()
        installFrameObservers(for: panel)

        MenuDebug.log("panel shown at \(panel.frame) level=\(panel.level.rawValue)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            MenuDebug.log("panel settled at \(self?.panel?.frame.origin.debugDescription ?? "nil")")
        }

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

    /// Saves the frame on moves and resizes, keeps the panel on its screen after
    /// content sizing grows it, and follows display changes.
    private func installFrameObservers(for panel: NSPanel) {
        let center = NotificationCenter.default
        let save: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.saveFrame() }
        }
        for name in [NSWindow.didMoveNotification, NSWindow.didEndLiveResizeNotification] {
            frameTokens.append(center.addObserver(forName: name, object: panel, queue: .main, using: save))
        }
        let clamp: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel, !panel.inLiveResize, !self.isFitting else { return }
                Self.clampToScreen(panel)
            }
        }
        frameTokens.append(
            center.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main, using: clamp))
        let screens: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel else { return }
                self.ensureOnScreen(panel)
            }
        }
        screenToken = center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: screens)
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
        // `MenuView` moves the panel with its own drag gesture. AppKit's background
        // drag would take the press first wherever SwiftUI reports no control under
        // the pointer, and a click on a row could end as a zero-length window move.
        panel.isMovableByWindowBackground = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        return panel
    }

    /// Shifts the window so its whole frame sits inside its screen's visible area.
    static func clampToScreen(_ window: NSWindow) {
        guard let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
        var frame = window.frame
        frame.origin.x = min(max(frame.minX, visible.minX), max(visible.maxX - frame.width, visible.minX))
        frame.origin.y = min(max(frame.minY, visible.minY), max(visible.maxY - frame.height, visible.minY))
        guard frame.origin != window.frame.origin else { return }
        MenuDebug.log("panel clamped to screen: \(window.frame.origin) -> \(frame.origin)")
        window.setFrameOrigin(frame.origin)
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

    private var isFitting = false

    /// Resizes the panel to `size`, keeping the top-left corner in place.
    ///
    /// The resize is instant and guarded, so the resize notifications it causes can
    /// never start another fit.
    func fit(to size: CGSize) {
        guard let panel, !isFitting else { return }
        isFitting = true
        defer { isFitting = false }
        MenuDebug.log("panel fit to \(size) from \(panel.frame.size)")
        Self.fit(window: panel, to: size)
    }

    /// Resizes the window to the content size, anchored at its top edge. False when it already fits.
    @discardableResult
    static func fit(window: NSWindow, to size: CGSize) -> Bool {
        guard size.width > 0, size.height > 0 else { return false }
        let current = window.contentRect(forFrameRect: window.frame)
        guard abs(current.height - size.height) > 0.5 || abs(current.width - size.width) > 0.5 else { return false }
        var next = current
        next.origin.y = current.maxY - size.height
        next.size = size
        if let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame, next.minY < visible.minY {
            next.origin.y = visible.minY
        }
        window.setFrame(window.frameRect(forContentRect: next), display: true, animate: false)
        return true
    }

    func windowWillClose(_ notification: Notification) {
        saveFrame()
        hosting = nil
        for token in frameTokens {
            NotificationCenter.default.removeObserver(token)
        }
        frameTokens = []
        removeDockMonitor()
        if let screenToken {
            NotificationCenter.default.removeObserver(screenToken)
        }
        screenToken = nil
        panel = nil
        onClose?()
    }
}

/// The panel's hosting view. The panel never activates Marge and is rarely key, so
/// every click is a first click. AppKit asks the view under the pointer whether to
/// deliver it. Where that view is this one, the chrome around the list, the click is
/// delivered instead of only making the panel key. SwiftUI answers for the rows
/// itself. The view also never offers a press to AppKit as a window drag.
final class PanelHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var mouseDownCanMoveWindow: Bool { false }
}
