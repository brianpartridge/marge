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

    /// SwiftUI names the Settings scene's window by identifier. The title can change
    /// with the selected pane, so it is only a fallback.
    private static func isSettingsWindow(_ window: NSWindow) -> Bool {
        guard window.styleMask.contains(.titled) else { return false }
        if let identifier = window.identifier?.rawValue, identifier.localizedCaseInsensitiveContains("settings") {
            return true
        }
        return window.title.hasSuffix("Settings")
    }

    private static func bringForward() {
        guard let window = NSApp.windows.first(where: Self.isSettingsWindow) else {
            let listing = NSApp.windows.map { "\(type(of: $0)) '\($0.title)' id=\($0.identifier?.rawValue ?? "-")" }
            MenuDebug.log("settings window not found among: \(listing.joined(separator: "; "))")
            return
        }
        // Like System Settings: content under a transparent title bar, no title text.
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbar = nil
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        MenuDebug.log(
            "settings window key=\(window.isKeyWindow) visible=\(window.isVisible) appActive=\(NSApp.isActive)")

        // Debug aid: `MARGE_SETTINGS_SNAPSHOT=<path.png>` writes the window's content after it settles.
        if let path = ProcessInfo.processInfo.environment["MARGE_SETTINGS_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard let content = window.contentView else { return }
                if RenderPreview.writePNG(of: content, to: path) {
                    MenuDebug.log("settings snapshot \(path) size=\(content.bounds.size)")
                }
            }
        }
    }
}
