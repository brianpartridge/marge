import AppKit
import MargeCore
import SwiftUI

@main
enum Entry {
    static func main() async {
        if CommandLine.arguments.contains("--dump") {
            let status = await Dump.run()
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
    }
}
