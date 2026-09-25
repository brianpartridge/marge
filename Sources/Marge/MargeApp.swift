import AppKit
import MargeCore
import SwiftUI

@main
enum Entry {
    static func main() async {
        let arguments = CommandLine.arguments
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

    var body: some Scene {
        MenuBarExtra {
            MenuView(model: model)
        } label: {
            MenuBarLabel(rollup: model.rollup)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep Marge out of the Dock. `LSUIElement` does the same for the bundled app.
        NSApp.setActivationPolicy(.accessory)
        Notifier.shared.activate()

        // Debug aid: `MARGE_TEST_NOTIFICATION=1` posts a sample notification at launch.
        if ProcessInfo.processInfo.environment["MARGE_TEST_NOTIFICATION"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                Notifier.shared.postTest()
            }
        }

        // Debug aid: `MARGE_AUTO_OPEN=<seconds>` opens the menu after a delay.
        if let seconds = ProcessInfo.processInfo.environment["MARGE_AUTO_OPEN"].flatMap(Double.init) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                Self.openStatusItemMenu()
            }
        }
    }

    /// Clicks the status bar button that `MenuBarExtra` created.
    static func openStatusItemMenu() {
        for window in NSApp.windows {
            guard String(describing: type(of: window)).contains("StatusBarWindow"),
                let button = findStatusBarButton(in: window.contentView)
            else { continue }
            MenuDebug.log("auto-open: clicking status item")
            button.performClick(nil)
            return
        }
        MenuDebug.log("auto-open: no status bar button found in \(NSApp.windows.count) windows")
    }

    private static func findStatusBarButton(in view: NSView?) -> NSStatusBarButton? {
        guard let view else { return nil }
        if let button = view as? NSStatusBarButton { return button }
        for subview in view.subviews {
            if let found = findStatusBarButton(in: subview) { return found }
        }
        return nil
    }
}
