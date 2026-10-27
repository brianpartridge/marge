import Foundation
import MargeCore

/// The self-hosted CI fleet: the runners GitHub lists, Tartelet's VMs, and the jobs on them or waiting.
extension AppModel {
    // MARK: - CI fleet

    /// Seconds between fleet polls while the list is on screen, and while it is hidden or you are idle.
    static let fleetActiveInterval: TimeInterval = 30
    static let fleetHiddenInterval: TimeInterval = 120

    var showsFleet: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.fleetEnabled) as? Bool ?? true
    }

    /// True when the fleet block shows under the list. The footer indicator toggles it.
    var showsFleetInList: Bool {
        showsFleet && fleetListShown
    }

    func toggleFleetList() {
        fleetListShown.toggle()
        UserDefaults.standard.set(fleetListShown, forKey: SettingsKey.fleetInList)
    }

    var fleetLabel: String {
        let stored = UserDefaults.standard.string(forKey: SettingsKey.fleetLabel) ?? ""
        return stored.isEmpty ? SettingsKey.defaultFleetLabel : stored
    }

    var tartPath: String {
        let stored = UserDefaults.standard.string(forKey: SettingsKey.tartPath) ?? ""
        return stored.isEmpty ? TartClient.defaultPath : stored
    }

    /// Polls the fleet on its own cadence. Jobs and runners come from GitHub, the VMs from `tart list`.
    func startFleetPolling() {
        fleetTask?.cancel()
        fleetTask = nil
        guard showsFleet else {
            fleet = nil
            fleetStatus = "Off"
            return
        }
        if Self.wantsSample {
            fleet = .sample
            fleetStatus = "Sample data"
            // Debug aid: `MARGE_AUTO_FLEET_TOGGLE=<seconds>` opens or closes the fleet block after a delay,
            // to watch the pop-down follow a height change.
            if let seconds = ProcessInfo.processInfo.environment["MARGE_AUTO_FLEET_TOGGLE"].flatMap(Double.init) {
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.toggleFleetList() }
            }
            return
        }
        guard let api = Self.lastAPI else {
            fleet = nil
            fleetStatus = "No GitHub source"
            return
        }
        let label = fleetLabel
        let tart = TartClient(path: tartPath)
        fleetStatus = "Starting"
        fleetTask = Task { [weak self] in
            // The keychain read may prompt, so it waits here instead of on the main thread.
            let runnersAPI = await RunnersTokenStore.load().map { GitHubAPI(tokenProvider: StaticTokenProvider($0)) }
            let client = GitHubActionsFleet(api: api, runnersAPI: runnersAPI, label: label)
            while !Task.isCancelled {
                guard let self else { return }
                if !self.isPaused {
                    await self.pollFleet(client: client, tart: tart)
                }
                await self.waitForNextFleetPoll(from: .now)
            }
        }
    }

    private func pollFleet(client: GitHubActionsFleet, tart: TartClient) async {
        let repositories = Set(pullRequests.map(\.id.repositoryName)).sorted()
        guard !repositories.isEmpty else {
            fleetStatus = "Waiting for the first pull request list"
            return
        }
        if let budget = await client.lastRateLimit, budget.remaining < 100 {
            fleetStatus = "Paused: REST budget low, \(budget.remaining) left"
            return
        }
        let stamp = Date.now.formatted(date: .omitted, time: .shortened)
        do {
            let jobs = try await client.jobs(in: repositories)
            let runners = await client.runners(in: repositories)
            let vms = await Self.fleetVMs(tart: tart)
            fleet = FleetSnapshot(
                vms: FleetVM.merge(local: vms.vms, runners: runners.runners),
                jobs: jobs,
                hasRunnerList: !runners.runners.isEmpty,
                durations: await client.durations
            )
            let notes = [vms.note, runners.note, RunnersTokenStore.lastProblem].compactMap { $0 }
            fleetStatus = (["\(fleet?.summary ?? "") at \(stamp)"] + notes).joined(separator: ". ")
        } catch {
            fleetStatus = "Error at \(stamp): \(error.localizedDescription)"
        }
    }

    /// The fleet's VMs from Tart, off the main thread. The note says why the list is empty.
    private static func fleetVMs(tart: TartClient) async -> (vms: [FleetVM], note: String?) {
        guard tart.isInstalled else { return ([], "tart not found at \(tart.path)") }
        let tartelet = TarteletSettings.read()
        do {
            let listed = try await Task.detached(priority: .utility) { try tart.listVirtualMachines() }.value
            return (TartClient.fleet(from: listed, tartelet: tartelet), nil)
        } catch {
            return ([], error.localizedDescription)
        }
    }

    private var fleetPollInterval: TimeInterval {
        isListPresented && !isUserIdle ? Self.fleetActiveInterval : Self.fleetHiddenInterval
    }

    /// Sleeps one fleet interval in naps, so presentation changes apply within `pollNap`.
    private func waitForNextFleetPoll(from start: Date) async {
        while !Task.isCancelled {
            let remaining = start.addingTimeInterval(fleetPollInterval).timeIntervalSinceNow
            if remaining <= 0 {
                return
            }
            try? await Task.sleep(for: .seconds(min(remaining, Self.pollNap)))
        }
    }
}
