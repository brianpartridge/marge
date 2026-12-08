import AppKit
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
        fleetTracker.reset()
        fleetHealth = .healthy
        fleetHost = nil
        guard showsFleet else {
            fleet = nil
            fleetStatus = "Off"
            return
        }
        if Self.wantsSample {
            fleet = .sample
            fleetStatus = "Sample data"
            // Debug aid: `MARGE_SAMPLE_FLEET_SPARE=1` shows this Mac as a spare host, without its VMs.
            if ProcessInfo.processInfo.environment["MARGE_SAMPLE_FLEET_SPARE"] == "1" {
                fleet = .sampleSpare
                fleetHost = .sampleSpare
            }
            // Debug aid: `MARGE_SAMPLE_FLEET_DOWN=1` shows a fleet with one VM stopped for 23 hours.
            if ProcessInfo.processInfo.environment["MARGE_SAMPLE_FLEET_DOWN"] == "1" {
                let halfDown = FleetSnapshot.sampleHalfDown
                fleet = halfDown
                let now = Date.now
                for offset in stride(from: -23 * 3600.0, through: 0, by: 120) {
                    fleetHealth = fleetTracker.update(snapshot: halfDown, tarteletRunning: true, now: now + offset)
                }
            }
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
        // One read of Tartelet per poll, so the lanes and the health check see the same host.
        let host = Self.readFleetHost()
        fleetHost = host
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
        let runners = await client.runners(in: repositories)
        let vms = await Self.fleetVMs(tart: tart, host: host)
        // A spare host leaves out the offline runners that GitHub still lists for its clones.
        let lanes = host.lanes(local: vms.vms, runners: runners.runners)
        let inventory = FleetInventory(local: vms.isComplete, runners: runners.isComplete)
        let repository = repositories[0]
        do {
            let jobs = try await client.jobs(in: repositories)
            let snapshot = FleetSnapshot(
                vms: lanes,
                jobs: jobs,
                hasRunnerList: !runners.runners.isEmpty,
                durations: await client.durations
            )
            fleet = snapshot
            updateFleetHealth(snapshot, host: host, inventory: inventory, repository: repository)
            let notes = [vms.note, runners.note, RunnersTokenStore.lastProblem].compactMap { $0 }
            fleetStatus = (["\(fleet?.summary ?? "") at \(stamp)"] + notes).joined(separator: ". ")
        } catch {
            // The lanes' health does not need the jobs, so a job list error does not hide a down lane.
            let lanesOnly = FleetSnapshot(vms: lanes, jobs: [], hasRunnerList: !runners.runners.isEmpty)
            fleet = lanesOnly
            updateFleetHealth(lanesOnly, host: host, inventory: inventory, repository: repository)
            fleetStatus = "Error at \(stamp): \(error.localizedDescription)"
        }
        let lanesText = "host=\(host.title ?? "none") lanes=\(lanes.map(\.name))"
        let healthText = "health=\(fleetHealth.badge) pending=\(fleetHealth.hasPendingFault)"
        MenuDebug.log("fleet: \(fleetStatus) | \(lanesText) \(healthText) degraded=\(fleetHealth.isDegraded)")
    }

    /// Records the poll in the tracker and posts a notification when the fleet's health changes.
    private func updateFleetHealth(
        _ snapshot: FleetSnapshot, host: FleetHost, inventory: FleetInventory, repository: String
    ) {
        let now = Date.now
        fleetHealth = fleetTracker.update(
            snapshot: snapshot, tarteletRunning: host.tarteletRunning, inventory: inventory,
            outOfService: host.spareCloneNames, now: now)
        guard let url = URL(string: "https://github.com/\(repository)/actions"),
            let event = fleetTracker.notification(for: fleetHealth, url: url, now: now),
            notificationSettings.allows(event.kind)
        else { return }
        Notifier.shared.post([event])
    }

    /// One read of this Mac's VMs.
    private struct LocalVMs {
        var vms: [FleetVM] = []
        /// Why the list is empty, when that is a problem. A spare host has no note.
        var note: String?
        /// False only when `tart list` failed: a spare host and a Mac without tart have no local list to miss.
        var isComplete = true
    }

    /// This Mac's VMs from Tart, off the main thread.
    private static func fleetVMs(tart: TartClient, host: FleetHost) async -> LocalVMs {
        guard !host.isSpare else { return LocalVMs() }
        guard tart.isInstalled else { return LocalVMs(note: "tart not found at \(tart.path)") }
        do {
            let listed = try await Task.detached(priority: .utility) { try tart.listVirtualMachines() }.value
            return LocalVMs(vms: host.localLanes(from: listed))
        } catch {
            return LocalVMs(note: error.localizedDescription, isComplete: false)
        }
    }

    /// Tartelet on this Mac: its settings, and whether it runs. Tartelet starts and recycles
    /// the local VMs. `FleetHost` decides whether this Mac serves the fleet or is a spare.
    static func readFleetHost() -> FleetHost {
        FleetHost(
            tartelet: TarteletSettings.read(),
            tarteletIsRunning: NSWorkspace.shared.runningApplications.contains {
                $0.bundleIdentifier == TartClient.tarteletDomain
            })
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
