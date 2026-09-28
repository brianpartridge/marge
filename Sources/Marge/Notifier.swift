import AppKit
import MargeCore
import UserNotifications

/// Posts macOS notifications for planned events and opens the pull request on click.
///
/// Notifications need a bundled app with a bundle identifier. Run from `swift run`
/// there is none, and every call becomes a no-op that logs under `MARGE_DEBUG`.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    /// True inside `Marge.app`. False for the bare executable.
    let isAvailable = Bundle.main.bundleIdentifier != nil

    private var center: UNUserNotificationCenter? {
        isAvailable ? UNUserNotificationCenter.current() : nil
    }

    /// Call once at launch so clicks arrive even before the first refresh.
    func activate() {
        center?.delegate = self
    }

    /// Asks for permission. `completion` runs on the main actor with the answer.
    func requestAuthorization(completion: (@MainActor (Bool) -> Void)? = nil) {
        guard let center else {
            MenuDebug.log("notifications unavailable: no bundle identifier")
            completion?(false)
            return
        }
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            MenuDebug.log(
                "notification authorization granted=\(granted) error=\(error.map(String.init(describing:)) ?? "none")")
            Task { @MainActor in completion?(granted) }
        }
    }

    func post(_ events: [NotificationEvent]) {
        guard !events.isEmpty else { return }
        guard let center else {
            for event in events {
                MenuDebug.log("would notify: \(event.title): \(event.body)")
            }
            return
        }
        for event in events {
            let content = UNMutableNotificationContent()
            content.title = event.title
            content.body = event.body
            content.sound = .default
            content.userInfo = ["url": event.url.absoluteString]
            let request = UNNotificationRequest(identifier: event.identifier, content: content, trigger: nil)
            center.add(request) { error in
                MenuDebug.log("notified \(event.identifier) error=\(error.map(String.init(describing:)) ?? "none")")
            }
        }
    }

    /// Posts one sample notification so the user can check permission and look.
    func postTest() {
        requestAuthorization { [weak self] granted in
            guard granted else { return }
            self?.postSample()
        }
    }

    private func postSample() {
        let sample = NotificationEvent(
            kind: .readyForYou,
            title: "Ready for you",
            body: "example/widgets#101 Add retry to network layer",
            url: URL(string: "https://github.com/example/widgets/pull/101")!,
            identifier: "test:\(Date().timeIntervalSince1970)"
        )
        post([sample])
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let raw = response.notification.request.content.userInfo["url"] as? String
        guard let raw, let url = URL(string: raw) else { return }
        await MainActor.run {
            NSWorkspace.shared.open(url)
        }
    }
}
