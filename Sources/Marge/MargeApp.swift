import AppKit
import MargeCore
import SwiftUI

@main
enum Entry {
    static func main() async {
        let arguments = CommandLine.arguments
        if arguments.contains("--help") || arguments.contains("-h") {
            print(Help.text)
            exit(0)
        }
        if arguments.contains("--dump") {
            let status = await Dump.run()
            exit(status)
        }
        if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
            let status = await RenderPreview.run(to: arguments[index + 1])
            exit(status)
        }
        MargeApp.main()
    }
}

struct MargeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    /// Follows the presence setting. SwiftUI also clears it when the user drags the
    /// item out of the menu bar; Marge then moves to the Dock so it stays reachable.
    private var menuBarInserted: Binding<Bool> {
        Binding(
            get: { model.presence.showsMenuBarItem },
            set: { inserted in
                if !inserted, model.presence == .menuBar {
                    model.setPresence(.dock)
                }
            }
        )
    }

    var body: some Scene {
        MenuBarExtra(isInserted: menuBarInserted) {
            MenuView(model: model)
        } label: {
            MenuBarItem(
                label: MenuBarLabel(
                    rollup: model.rollup,
                    hiddenSections: model.menuBarHiddenSections,
                    fleetHealth: model.showsFleet ? model.fleetHealth : .healthy
                )
            )
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: model)
        }
        // Like System Settings: content under a transparent title bar, no title text.
        // Set here, at creation, so SwiftUI reports the title bar as a safe area inset.
        .windowStyle(.hiddenTitleBar)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The model, for Dock clicks and the presence setting.
    static weak var model: AppModel?

    /// Docks the floating panel when the status item is clicked while the panel is out.
    private var statusItemClicks: StatusItemClickMonitor?

    func applicationDidFinishLaunching(_ notification: Notification) {
        SettingsMigration.migrateIfNeeded()
        replaceOlderInstances()
        statusItemClicks = StatusItemClickMonitor { Self.model }
        statusItemClicks?.install()
        // Menu bar only by default. `LSUIElement` in the bundle does the same until
        // the presence setting says otherwise.
        NSApp.setActivationPolicy(AppPresence.stored.activationPolicy)
        MenuDebug.log("presence \(AppPresence.stored.rawValue): policy=\(NSApp.activationPolicy().rawValue)")
        MenuDebug.log("login item: \(LoginItem.statusText)")
        Notifier.shared.activate()
        MenuDebug.log("app icon: \(NSApp.applicationIconImage.size) bundle=\(Bundle.main.bundleIdentifier ?? "none")")

        // Debug aid: `MARGE_TEST_NOTIFICATION=1` posts a sample notification at launch.
        if ProcessInfo.processInfo.environment["MARGE_TEST_NOTIFICATION"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                Notifier.shared.postTest()
            }
        }

        // Debug aid: `MARGE_AUTO_OPEN=<seconds>[,<seconds>…]` clicks the status item at each delay.
        // A second click closes the menu again.
        let autoOpen = ProcessInfo.processInfo.environment["MARGE_AUTO_OPEN"] ?? ""
        for seconds in autoOpen.split(separator: ",").compactMap({ Double($0) }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                Self.openStatusItemMenu()
            }
        }
        // Debug aid: `MARGE_AUTO_CLICK=<seconds>[,<seconds>…]` posts a mouse click on the
        // status item at each delay. Unlike `MARGE_AUTO_OPEN`, the click monitor sees it.
        let autoClick = ProcessInfo.processInfo.environment["MARGE_AUTO_CLICK"] ?? ""
        for seconds in autoClick.split(separator: ",").compactMap({ Double($0) }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                Self.clickStatusItem()
            }
        }
        AutoClick.schedule()
        StatusItemSnapshot.schedule()
    }

    /// A new launch replaces any older instance of the bundled app, so a rebuild or
    /// an install never leaves two menu bar items. The bare executable has no bundle
    /// identifier and is left alone.
    private func replaceOlderInstances() {
        guard let identifier = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        for other in others {
            MenuDebug.log(
                "terminating older instance pid=\(other.processIdentifier) at \(other.bundleURL?.path ?? "?")")
            other.terminate()
        }
    }

    /// A click on the Dock icon shows the floating panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Self.model?.showFromDock()
        return false
    }

    /// Posts a mouse down and up on the status bar button through the event queue,
    /// so the click monitor sees them like a user's click. `performClick` skips it.
    static func clickStatusItem() {
        guard let button = statusBarButton(), let window = button.window else {
            MenuDebug.log("auto-click: no status bar button found")
            return
        }
        let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        MenuDebug.log("auto-click: posting a click at \(point) in window \(window.windowNumber)")
        let target = button.target.map { String(describing: type(of: $0)) } ?? "nil"
        let action = button.action.map(NSStringFromSelector) ?? "nil"
        MenuDebug.log("auto-click: button target=\(target) action=\(action) window=\(type(of: window))")
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            if let event {
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    /// Clicks the status bar button that `MenuBarExtra` created.
    static func openStatusItemMenu() {
        guard let button = statusBarButton() else {
            MenuDebug.log("auto-open: no status bar button found in \(NSApp.windows.count) windows")
            return
        }
        MenuDebug.log("auto-open: clicking status item")
        button.performClick(nil)
    }

    /// The status bar button that `MenuBarExtra` created, if it exists yet.
    ///
    /// SwiftUI keeps more than one status bar window. With a screen, the one that
    /// sits on that screen's menu bar wins.
    static func statusBarButton(on screen: NSScreen? = nil) -> NSStatusBarButton? {
        var candidates: [(NSStatusBarButton, NSRect)] = []
        for window in NSApp.windows {
            guard isStatusBarWindow(window), let button = findStatusBarButton(in: window.contentView)
            else { continue }
            candidates.append((button, window.frame))
        }
        if let screen {
            let menuBarBottom = screen.visibleFrame.maxY
            if let onMenuBar = candidates.first(where: { abs($0.1.minY - menuBarBottom) < 1 }) {
                return onMenuBar.0
            }
        }
        return candidates.first(where: { $0.1.minY >= 0 })?.0 ?? candidates.first?.0
    }

    /// True for the windows SwiftUI makes for the status item.
    static func isStatusBarWindow(_ window: NSWindow) -> Bool {
        String(describing: type(of: window)).contains("StatusBarWindow")
    }

    static func findStatusBarButton(in view: NSView?) -> NSStatusBarButton? {
        guard let view else { return nil }
        if let button = view as? NSStatusBarButton { return button }
        for subview in view.subviews {
            if let found = findStatusBarButton(in: subview) { return found }
        }
        return nil
    }
}
