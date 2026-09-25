import AppKit
import Foundation

/// Reports when the screen locks or the Mac sleeps, and when it comes back.
///
/// It lives as long as the model, so it never unregisters.
@MainActor
final class ScreenLockObserver {
    private struct Source {
        let center: NotificationCenter
        let name: Notification.Name
        let pauses: Bool
    }

    private var tokens: [any NSObjectProtocol] = []

    /// Called with true when polling should pause and false when it should resume.
    init(onChange: @escaping @MainActor (Bool) -> Void) {
        let distributed = DistributedNotificationCenter.default()
        let workspace = NSWorkspace.shared.notificationCenter
        let sources = [
            Source(center: distributed, name: Notification.Name("com.apple.screenIsLocked"), pauses: true),
            Source(center: distributed, name: Notification.Name("com.apple.screenIsUnlocked"), pauses: false),
            Source(center: workspace, name: NSWorkspace.willSleepNotification, pauses: true),
            Source(center: workspace, name: NSWorkspace.didWakeNotification, pauses: false),
        ]
        for source in sources {
            let token = source.center.addObserver(forName: source.name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { onChange(source.pauses) }
            }
            tokens.append(token)
        }
    }
}
