import Foundation
import MargeCore

/// The GitHub notifications feed as an early-refresh trigger.
extension AppModel {
    // MARK: - Notifications feed trigger

    var useFeedTrigger: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.useFeedTrigger) as? Bool ?? true
    }

    /// Polls the GitHub notifications feed and refreshes when a pull request has activity.
    func startFeedPolling() {
        feedTask?.cancel()
        feedTask = nil
        guard useFeedTrigger, !Self.wantsSample, let api = Self.lastAPI else {
            feed = nil
            feedStatus = Self.wantsSample ? "Off with sample data" : "Off"
            return
        }
        let feed = GitHubNotificationsFeed(api: api)
        self.feed = feed
        feedStatus = "Starting"
        feedTask = Task { [weak self] in
            var interval: TimeInterval = 60
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard let self, !Task.isCancelled else { return }
                if self.isPaused {
                    continue
                }
                do {
                    let poll = try await feed.poll()
                    interval = poll.interval
                    let stamp = Date.now.formatted(date: .omitted, time: .shortened)
                    if poll.notModified {
                        self.feedStatus = "No change at \(stamp)"
                    } else if poll.events.isEmpty {
                        self.feedStatus = "No pull request activity at \(stamp)"
                    } else {
                        let ids = poll.events.map(\.id.description).joined(separator: ", ")
                        MenuDebug.log("feed trigger: \(ids)")
                        if PollingBackoff.shouldSkipExtraRefresh(self.rateLimit) {
                            self.feedStatus = "Activity at \(stamp), refresh skipped: API budget low"
                        } else {
                            self.feedStatus = "Activity at \(stamp): \(ids)"
                            await self.refresh()
                        }
                    }
                } catch {
                    self.feedStatus = "Error: \(error.localizedDescription)"
                    interval = 300
                }
            }
        }
    }
}
