import Foundation
import MargeCore

/// CI quotas: the minutes each provider's plan includes and how many are used.
extension AppModel {
    // MARK: - Quotas

    /// Billing data changes slowly, and GitHub updates it a few times an hour.
    static let quotaInterval: TimeInterval = 15 * 60
    static let quotaRetryInterval: TimeInterval = 30

    var showsActionsQuota: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.actionsQuotaEnabled) as? Bool ?? true
    }

    var actionsIncludedMinutes: IncludedMinutes {
        IncludedMinutes.parse(UserDefaults.standard.string(forKey: SettingsKey.actionsIncludedMinutes) ?? "")
    }

    /// Off by default: it needs `asc` and an Apple web session.
    var showsXcodeCloudQuota: Bool {
        UserDefaults.standard.bool(forKey: SettingsKey.xcodeCloudQuotaEnabled)
    }

    static var ascClient: AscClient {
        let defaults = UserDefaults.standard
        return AscClient(
            path: defaults.string(forKey: SettingsKey.ascPath) ?? "",
            appleID: defaults.string(forKey: SettingsKey.ascAppleID) ?? "")
    }

    /// True when any quota provider is on. The footer shows the quota line.
    var showsQuotas: Bool { showsActionsQuota || showsXcodeCloudQuota }

    /// A client that reads the `gh` token when it first asks, from the path in Settings.
    static func makeCLIAPI() -> GitHubAPI {
        let ghPath = UserDefaults.standard.string(forKey: SettingsKey.ghPath).flatMap { $0.isEmpty ? nil : $0 }
        return GitHubAPI(tokenProvider: GitHubCLITokenProvider(explicitPath: ghPath))
    }

    /// The accounts that own a pull request repository, sorted.
    var actionsOwners: [String] {
        Set(pullRequests.compactMap { $0.id.repositoryName.split(separator: "/").first.map(String.init) }).sorted()
    }

    /// Polls every quota provider that is on, on one slow cadence.
    func startQuotaPolling() {
        quotaTask?.cancel()
        quotaTask = nil
        if !showsActionsQuota {
            quotas.remove(.githubActions)
        }
        if !showsXcodeCloudQuota {
            quotas.remove(.xcodeCloud)
        }
        guard showsQuotas else {
            quotaStatus = "Off"
            return
        }
        if Self.wantsSample {
            quotas = .sample()
            quotaStatus = "Sample data"
            return
        }
        quotaStatus = "Starting"
        quotaTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                var interval = Self.quotaInterval
                if !self.isPaused, await self.pollQuotas() == false {
                    // The first pull request list names the accounts. Try again soon.
                    interval = Self.quotaRetryInterval
                }
                await self.waitForNextQuotaPoll(from: .now, interval: interval)
            }
        }
    }

    /// Returns false when an account list was not ready, so the next poll comes soon.
    private func pollQuotas() async -> Bool {
        var ready = true
        let stamp = Date.now.formatted(date: .omitted, time: .shortened)
        var notes: [String] = []
        if showsActionsQuota {
            let owners = actionsOwners
            polledActionsOwners = owners
            if owners.isEmpty, lastRefresh == nil {
                notes.append("GitHub Actions: waiting for the first pull request list")
                ready = false
            } else if owners.isEmpty {
                // A refresh with no open pull requests names no accounts, so old readings go.
                quotas.remove(.githubActions)
                notes.append("GitHub Actions: no pull request repositories at \(stamp)")
            } else if Self.lastAPI != nil {
                // A fresh `gh` token each poll: after `gh auth refresh -s user` the next poll uses the
                // new scope. The source's client keeps its token until a 401, and billing refuses with 404.
                let api = Self.makeCLIAPI()
                // The runners token first: it may carry the Plan permission that the `gh` token lacks.
                let runnersAPI = RunnersTokenStore.openedToken.map { GitHubAPI(tokenProvider: StaticTokenProvider($0)) }
                let reader = GitHubActionsQuota(
                    apis: [runnersAPI, api].compactMap { $0 }, included: actionsIncludedMinutes)
                let readings = await reader.readings(owners: owners)
                // A settings change cancels this poll. Its readings may be for an old setting.
                guard !Task.isCancelled else { return true }
                quotas.replace(.githubActions, with: readings)
                let read = readings.filter { $0.usage != nil }.count
                notes.append("GitHub Actions: \(read) of \(readings.count) accounts read at \(stamp)")
            } else {
                notes.append("GitHub Actions: no GitHub source")
            }
        }
        if showsXcodeCloudQuota {
            let asc = Self.ascClient
            // `asc` waits on App Store Connect, so it runs off the main thread.
            let reading = await Task.detached(priority: .utility) { asc.reading() }.value
            guard !Task.isCancelled else { return true }
            quotas.replace(.xcodeCloud, with: [reading])
            notes.append("Xcode Cloud: \(reading.usage == nil ? "failed" : "read") at \(stamp)")
        }
        quotaStatus = notes.joined(separator: ". ")
        return ready
    }

    /// Sleeps one quota interval in naps, so a pause or a settings change applies soon.
    /// A change in the accounts ends the wait, so a new account is read and a gone one is dropped.
    private func waitForNextQuotaPoll(from start: Date, interval: TimeInterval) async {
        while !Task.isCancelled {
            let remaining = start.addingTimeInterval(interval).timeIntervalSinceNow
            if remaining <= 0 {
                return
            }
            // Not while paused: the poll skips its turn then, so the owners never catch up and
            // the loop would spin without a sleep.
            if !isPaused, showsActionsQuota, lastRefresh != nil, actionsOwners != polledActionsOwners {
                return
            }
            try? await Task.sleep(for: .seconds(min(remaining, Self.pollNap)))
        }
    }
}
