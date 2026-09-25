import AppKit
import SwiftUI

/// Opens the Settings window in front of every other app.
///
/// Marge is an accessory app and never becomes active on its own, so a settings
/// window opened from the menu would sit behind other apps. This activates Marge
/// and brings the window forward, whether it already exists or not.
@MainActor
enum SettingsWindow {
    /// - Parameter open: The SwiftUI `openSettings` environment action.
    static func show(open: () -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        open()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            bringForward()
        }
    }

    private static func bringForward() {
        guard
            let window = NSApp.windows.first(where: { $0.title.hasSuffix("Settings") && $0.styleMask.contains(.titled) }
            )
        else {
            MenuDebug.log("settings window not found among \(NSApp.windows.count) windows")
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        MenuDebug.log(
            "settings window key=\(window.isKeyWindow) visible=\(window.isVisible) appActive=\(NSApp.isActive)")
    }
}
