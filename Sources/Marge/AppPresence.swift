import AppKit
import Foundation

/// Where Marge shows itself: the menu bar, the Dock, or both.
enum AppPresence: String, CaseIterable, Identifiable {
    case menuBar
    case dock
    case both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .menuBar: "Menu bar"
        case .dock: "Dock"
        case .both: "Both"
        }
    }

    var showsMenuBarItem: Bool { self != .dock }
    var showsDockIcon: Bool { self != .menuBar }

    var activationPolicy: NSApplication.ActivationPolicy {
        showsDockIcon ? .regular : .accessory
    }

    /// The saved choice. `MARGE_PRESENCE=<menuBar|dock|both>` overrides it for a test run.
    static var stored: AppPresence {
        if let override = ProcessInfo.processInfo.environment["MARGE_PRESENCE"].flatMap(AppPresence.init(rawValue:)) {
            return override
        }
        return UserDefaults.standard.string(forKey: SettingsKey.presence).flatMap(AppPresence.init(rawValue:))
            ?? .menuBar
    }
}
