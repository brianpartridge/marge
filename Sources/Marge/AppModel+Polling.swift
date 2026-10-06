import Foundation
import MargeCore

/// The polling loop, its backoff, and the screen-lock pause.
extension AppModel {
    /// The longest single sleep. Each wake re-reads the interval, so a change applies
    /// within this time: when you come back from idle, the next refresh is at most this late.
    static let pollNap: TimeInterval = 5

    /// Starts the loop over. With `refreshNow` it refreshes first, else it waits one interval.
    func startPolling(refreshNow: Bool = true) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            var refreshFirst = refreshNow
            while !Task.isCancelled {
                guard let self else { return }
                if refreshFirst, !self.isPaused {
                    await self.refresh()
                }
                refreshFirst = true
                await self.waitForNextPoll(from: .now)
            }
        }
    }

    /// Sleeps until one interval has passed since `start`, in naps, re-reading the interval each time.
    private func waitForNextPoll(from start: Date) async {
        while !Task.isCancelled {
            updateIdle()
            let remaining = start.addingTimeInterval(nextPollInterval).timeIntervalSinceNow
            if remaining <= 0 {
                return
            }
            try? await Task.sleep(for: .seconds(min(remaining, Self.pollNap)))
        }
    }

    /// Reads the time since the last input and records whether you are idle.
    private func updateIdle() {
        let idle = UserIdle.seconds >= SettingsKey.idleThreshold
        guard idle != isUserIdle else { return }
        isUserIdle = idle
        MenuDebug.log(idle ? "idle: hidden interval applies" : "input again: active interval applies")
    }

    /// The interval for the current state: faster while the list is on screen and you are not idle.
    var pollInterval: Duration {
        let active = isListPresented && !isUserIdle
        let key = active ? SettingsKey.activePollIntervalSeconds : SettingsKey.pollIntervalSeconds
        let fallback = active ? SettingsKey.defaultActivePollIntervalSeconds : SettingsKey.defaultPollIntervalSeconds
        let stored = UserDefaults.standard.integer(forKey: key)
        let seconds = stored == 0 ? fallback : stored
        return .seconds(SettingsKey.nearestPollIntervalChoice(to: seconds))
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
