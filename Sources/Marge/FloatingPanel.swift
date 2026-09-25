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
    /// Called after the user closes the panel.
    var onClose: (() -> Void)?

    var isShown: Bool { panel?.isVisible ?? false }

    func show<Content: View>(_ content: Content) {
        if let panel {
            panel.orderFrontRegardless()
            return
        }

        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = [.intrinsicContentSize]

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
            styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hosting
        panel.title = "Marge"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        if !panel.setFrameUsingName(Self.frameName) {
            panel.center()
        }
        panel.setFrameAutosaveName(Self.frameName)
        panel.orderFrontRegardless()
        self.panel = panel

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
        panel = nil
        onClose?()
    }
}
