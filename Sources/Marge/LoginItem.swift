import Foundation
import ServiceManagement

/// Registers Marge as a login item through the system's login-item service.
///
/// The bare executable has no bundle, so the service cannot register it; the
/// toggle then explains that the bundled app is needed.
@MainActor
enum LoginItem {
    static let isAvailable = Bundle.main.bundleIdentifier != nil

    static var isEnabled: Bool {
        guard isAvailable else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    /// A short line for the settings pane about the current state.
    static var statusText: String {
        guard isAvailable else { return "Needs the bundled app (make run)." }
        switch SMAppService.mainApp.status {
        case .enabled: return "Marge starts when you log in."
        case .requiresApproval: return "Approve Marge under System Settings › General › Login Items."
        case .notFound: return "The login item is not registered."
        case .notRegistered: return "Marge does not start at login."
        @unknown default: return "Unknown state."
        }
    }

    /// Turns the login item on or off. Throws when the service refuses.
    static func setEnabled(_ enabled: Bool) throws {
        guard isAvailable else { return }
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
        MenuDebug.log("login item enabled=\(enabled) status=\(SMAppService.mainApp.status.rawValue)")
    }
}
