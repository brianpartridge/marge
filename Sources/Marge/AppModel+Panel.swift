import AppKit
import Foundation
import MargeCore

/// The floating panel: detach, dock, and attach.
extension AppModel {
    // MARK: - Floating panel

    /// Opens the floating panel with the same content as the menu.
    ///
    /// - Parameter frame: Where to put it. Nil uses the remembered position.
    func detach(at frame: NSRect? = nil) {
        floatingPanel.onClose = { [weak self] in
            self?.isDetached = false
            UserDefaults.standard.set(false, forKey: SettingsKey.detached)
        }
        floatingPanel.onDock = { [weak self] in
            guard let self, self.presence.showsMenuBarItem else { return }
            self.dock()
        }
        floatingPanel.show(MenuView(model: self, isDetached: true), at: frame)
        isDetached = true
        UserDefaults.standard.set(true, forKey: SettingsKey.detached)

        // Debug aid: `MARGE_AUTO_DOCK=<seconds>` docks the panel after a delay.
        if let seconds = ProcessInfo.processInfo.environment["MARGE_AUTO_DOCK"].flatMap(Double.init) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.dock() }
        }
    }

    /// Records where the pop-down sits under the status item, for this run and the next.
    func notePopDownFrame(_ frame: NSRect) {
        popDownFrame = frame
        UserDefaults.standard.set(NSStringFromRect(frame), forKey: SettingsKey.popDownFrame)
    }

    /// Slides the panel to the pop-down's spot, then swaps it for the pop-down.
    ///
    /// - Parameter completion: Runs once the pop-down has replaced the panel.
    func dock(completion: (@MainActor () -> Void)? = nil) {
        let target = dockTarget()
        MenuDebug.log("dock: from \(floatingPanel.frame.map(String.init(describing:)) ?? "nil") to \(target)")
        floatingPanel.animate(to: target) { [weak self] in
            MenuDebug.log("dock: arrived at \(self?.floatingPanel.frame.map(String.init(describing:)) ?? "nil")")
            self?.attach()
            AppDelegate.openStatusItemMenu()
            completion?()
        }
    }

    /// The pop-down's frame with the panel's current size, or a spot under the status item.
    ///
    /// A remembered frame off every screen, from a display that is gone, is ignored.
    func dockTarget() -> NSRect {
        let size = floatingPanel.frame?.size ?? NSSize(width: 460, height: 400)
        if let home = popDownFrame, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(home) }) {
            return NSRect(x: home.minX, y: home.maxY - size.height, width: size.width, height: size.height)
        }
        let screen = NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // The pop-down's left edge lines up with the status item's left edge.
        var originX = visible.midX - size.width / 2
        if let button = AppDelegate.statusBarButton(on: screen), let statusWindow = button.window {
            originX = statusWindow.convertToScreen(button.frame).minX
        }
        originX = min(max(originX, visible.minX), visible.maxX - size.width)
        return NSRect(x: originX, y: visible.maxY - 2 - size.height, width: size.width, height: size.height)
    }

    /// Closes the floating panel. The menu bar item then opens the pop-down again.
    func attach() {
        floatingPanel.close()
    }

    // MARK: - Presence

    /// Applies a new presence: Dock icon, menu bar item, and a window to reach the app.
    func setPresence(_ newValue: AppPresence) {
        presence = newValue
        UserDefaults.standard.set(newValue.rawValue, forKey: SettingsKey.presence)
        applyPresence()
    }

    /// Sets the activation policy for the current presence and makes sure a window exists.
    func applyPresence() {
        NSApp.setActivationPolicy(presence.activationPolicy)
        if presence.showsDockIcon {
            NSApp.activate(ignoringOtherApps: true)
        }
        if !presence.showsMenuBarItem, !isDetached {
            detach()
        }
        MenuDebug.log("presence \(presence.rawValue): policy=\(NSApp.activationPolicy().rawValue)")
    }

    /// Shows the panel when the Dock icon is clicked and no window is visible.
    func showFromDock() {
        if isDetached {
            floatingPanel.show(MenuView(model: self, isDetached: true))
        } else {
            detach()
        }
    }
}
