import Foundation
import MargeCore

/// The polling loop, its backoff, and the screen-lock pause.
extension AppModel {
    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.isPaused {
                    await self.refresh()
                }
                let interval = self.nextPollInterval
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    /// The configured interval, stretched when the API budget runs low.
    var nextPollInterval: TimeInterval {
        let configured = TimeInterval(pollInterval.components.seconds)
        return PollingBackoff.interval(configured: configured, rateLimit: rateLimit)
    }

    /// True when polling is slower than configured because the budget is low.
    var isSlowed: Bool {
        PollingBackoff.isSlowed(rateLimit)
    }

    /// Pauses polling while the screen is locked. Resuming refreshes at once.
    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        MenuDebug.log(paused ? "paused: screen locked or asleep" : "resumed")
        if !paused {
            Task { await refresh() }
        }
    }
}
