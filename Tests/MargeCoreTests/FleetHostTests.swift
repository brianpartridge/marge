import Foundation
import Testing

@testable import MargeCore

/// The rule that tells a spare fleet host from a host that serves.
@Suite("Fleet host")
struct FleetHostTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let url = URL(string: "https://github.com/o/r/actions")!
    private let clones = ["macos-runner-tahoe-1", "macos-runner-tahoe-2"]
    private let miniLanes = ["mini-tahoe-1", "mini-tahoe-2"]

    /// Tartelet's settings on this Mac: two clones of the template.
    private func settings(startsOnLaunch: Bool) -> TarteletSettings {
        TarteletSettings(templateName: "macos-runner-tahoe", count: 2, startsOnLaunch: startsOnLaunch)
    }

    /// What `tart list` gives while Tartelet is quit: the template and its stopped clones.
    private var stoppedClones: [TartClient.ListedVM] {
        (["macos-runner-tahoe"] + clones).map { TartClient.ListedVM(name: $0, source: "local", running: false) }
    }

    private func runner(_ id: Int, _ name: String, online: Bool = true) -> FleetRunner {
        FleetRunner(
            id: id, name: name, isOnline: online, isBusy: false, labels: ["tartelet"], scope: "organization acme")
    }

    /// The runners of the host that serves the fleet, as GitHub lists them.
    private var miniRunners: [FleetRunner] {
        [runner(1, "mini-tahoe-1"), runner(2, "mini-tahoe-2")]
    }

    /// One poll's snapshot, made the way the app makes it.
    private func snapshot(
        _ host: FleetHost, listed: [TartClient.ListedVM], runners: [FleetRunner]
    ) -> FleetSnapshot {
        FleetSnapshot(
            vms: FleetVM.merge(local: host.localLanes(from: listed), runners: runners),
            jobs: [],
            hasRunnerList: !runners.isEmpty,
            fetchedAt: start)
    }

    /// Polls the tracker every two minutes from `from` to `to`. Returns the last health and the events.
    private func poll(
        _ tracker: inout FleetHealthTracker, _ host: FleetHost, listed: [TartClient.ListedVM],
        runners: [FleetRunner], inventory: FleetInventory = .complete, from: TimeInterval = 0,
        to: TimeInterval = 600
    ) -> (health: FleetHealth, events: [NotificationEvent]) {
        let snapshot = snapshot(host, listed: listed, runners: runners)
        var health = FleetHealth.healthy
        var events: [NotificationEvent] = []
        for offset in stride(from: from, through: to, by: 120) {
            let now = start + offset
            health = tracker.update(
                snapshot: snapshot, tarteletRunning: host.tarteletRunning, inventory: inventory, now: now)
            if let event = tracker.notification(for: health, url: url, now: now) {
                events.append(event)
            }
        }
        return (health, events)
    }

    @Test func aSpareGivesNoLocalLanesAndAHealthyFleet() {
        let host = FleetHost(tartelet: settings(startsOnLaunch: false), tarteletIsRunning: false)
        #expect(host.isSpare)
        #expect(host.tarteletRunning == nil)
        #expect(host.localLanes(from: stoppedClones).isEmpty)
        #expect(host.localLanes(from: []).isEmpty, "a clone that Tart does not list gives no lane either")

        let fleet = snapshot(host, listed: stoppedClones, runners: miniRunners)
        #expect(fleet.vms.map(\.name) == miniLanes)
        #expect(fleet.vms.allSatisfy { !$0.isLocal && fleet.state(of: $0) == .idle })
        #expect(!fleet.hasDownLane)
        #expect(fleet.summary == "0/2 busy")

        var tracker = FleetHealthTracker()
        let result = poll(&tracker, host, listed: stoppedClones, runners: miniRunners)
        #expect(result.health.badge == "2/2")
        #expect(!result.health.isDegraded)
        #expect(!result.health.hasPendingFault)
        #expect(tracker.tarteletMissingSince == nil)
        #expect(result.events.isEmpty)
    }

    @Test(arguments: [false, true])
    func aRunningTarteletServesWhateverTheLaunchSettingIs(startsOnLaunch: Bool) {
        let host = FleetHost(tartelet: settings(startsOnLaunch: startsOnLaunch), tarteletIsRunning: true)
        #expect(!host.isSpare)
        #expect(host.tarteletRunning == true)
        // The second clone is in a recycle: Tartelet deleted it, and Tart does not list it.
        let listed = [
            TartClient.ListedVM(name: "macos-runner-tahoe", source: "local", running: false),
            TartClient.ListedVM(name: "macos-runner-tahoe-1", source: "local", running: true),
        ]
        let lanes = host.localLanes(from: listed)
        #expect(lanes.map(\.name) == clones)
        #expect(lanes.map(\.isRunning) == [true, false])
        #expect(lanes.allSatisfy { $0.isLocal })
    }

    @Test func aQuitTarteletWithTheLaunchSettingOnIsAFault() {
        let host = FleetHost(tartelet: settings(startsOnLaunch: true), tarteletIsRunning: false)
        #expect(!host.isSpare)
        #expect(host.tarteletRunning == false)

        let fleet = snapshot(host, listed: stoppedClones, runners: miniRunners)
        #expect(fleet.vms.map(\.name) == clones + miniLanes)
        #expect(fleet.vms.prefix(2).allSatisfy { fleet.state(of: $0) == .stopped })
        #expect(fleet.hasDownLane)

        var tracker = FleetHealthTracker()
        let result = poll(&tracker, host, listed: stoppedClones, runners: miniRunners)
        #expect(result.health.badge == "2/4")
        #expect(result.health.downLanes.map(\.name) == clones)
        #expect(result.health.tarteletMissingSince == start)
        #expect(result.health.problems(now: start + 600).first == "Tartelet not running for 10 min")
        #expect(result.events.map(\.title) == ["CI fleet at 2 of 4 runners"])
    }

    @Test(arguments: [false, true])
    func aMacWithoutTarteletSettingsIsUnchanged(tarteletIsRunning: Bool) {
        let host = FleetHost(tartelet: nil, tarteletIsRunning: tarteletIsRunning)
        #expect(!host.isSpare)
        #expect(host.tarteletRunning == nil)
        let listed = [
            TartClient.ListedVM(name: "base", source: "local", running: false),
            TartClient.ListedVM(name: "base-3", source: "local", running: false),
            TartClient.ListedVM(name: "other-vm", source: "local", running: true),
        ]
        let lanes = host.localLanes(from: listed)
        #expect(lanes == TartClient.fleet(from: listed, tartelet: nil))
        #expect(lanes.map(\.name) == ["base-3"])
        #expect(lanes.map(\.isRunning) == [false])
    }

    @Test func aSpareDoesNotHideARunnerThatGitHubLists() {
        let host = FleetHost(tartelet: settings(startsOnLaunch: false), tarteletIsRunning: false)
        // GitHub still lists a runner with the name of a clone on this Mac, and it is offline.
        let runners = miniRunners + [runner(3, "macos-runner-tahoe-1", online: false)]
        let fleet = snapshot(host, listed: stoppedClones, runners: runners)
        #expect(fleet.vms.map(\.name) == ["macos-runner-tahoe-1"] + miniLanes)
        #expect(fleet.vms.allSatisfy { !$0.isLocal })
        #expect(fleet.state(of: fleet.vms[0]) == .offline)

        var tracker = FleetHealthTracker()
        let result = poll(&tracker, host, listed: stoppedClones, runners: runners)
        #expect(result.health.badge == "2/3")
        #expect(result.health.downLanes.map(\.name) == ["macos-runner-tahoe-1"])
        #expect(result.health.tarteletMissingSince == nil)
    }

    @Test func aHostThatGoesOutOfServiceRecovers() {
        var tracker = FleetHealthTracker()
        let serving = FleetHost(tartelet: settings(startsOnLaunch: true), tarteletIsRunning: false)
        let degraded = poll(&tracker, serving, listed: stoppedClones, runners: miniRunners)
        #expect(degraded.health.isDegraded)

        let spare = FleetHost(tartelet: settings(startsOnLaunch: false), tarteletIsRunning: false)
        let recovered = poll(&tracker, spare, listed: stoppedClones, runners: miniRunners, from: 720, to: 720)
        #expect(recovered.health.badge == "2/2")
        #expect(!recovered.health.hasPendingFault)
        #expect(tracker.downSince.isEmpty)
        #expect(recovered.events.map(\.title) == ["CI fleet back to 2 of 2 runners"])
    }

    @Test func aHostThatBecomesASpareDropsItsLanesWhileTheRunnerListIsUnread() {
        var tracker = FleetHealthTracker()
        let serving = FleetHost(tartelet: settings(startsOnLaunch: true), tarteletIsRunning: false)
        // A runner of the other host is offline too, so GitHub's list also holds a fault.
        let runners = [runner(1, "mini-tahoe-1"), runner(2, "mini-tahoe-2", online: false)]
        let degraded = poll(&tracker, serving, listed: stoppedClones, runners: runners)
        #expect(degraded.health.downLanes.map(\.name) == clones + ["mini-tahoe-2"])
        #expect(degraded.health.tarteletMissingSince == start)

        // The host becomes a spare while GitHub's runner list cannot be read.
        let spare = FleetHost(tartelet: settings(startsOnLaunch: false), tarteletIsRunning: false)
        let unread = FleetInventory(local: true, runners: false)
        let result = poll(
            &tracker, spare, listed: stoppedClones, runners: [], inventory: unread, from: 720, to: 1320)
        #expect(result.health.downLanes.map(\.name) == ["mini-tahoe-2"], "the unread runner stays down")
        #expect(tracker.downSince.keys.sorted() == ["mini-tahoe-2"], "the spare's own lanes are gone")
        #expect(result.health.tarteletMissingSince == nil)
        #expect(result.health.badge == "0/1")
        #expect(result.events.isEmpty)
    }

    @Test func aCloneThatGitHubListedStaysUntilACompleteRunnerList() {
        var tracker = FleetHealthTracker()
        let serving = FleetHost(tartelet: settings(startsOnLaunch: true), tarteletIsRunning: false)
        // GitHub lists the runner of the first clone, and it is offline.
        let runners = miniRunners + [runner(3, clones[0], online: false)]
        let degraded = poll(&tracker, serving, listed: stoppedClones, runners: runners)
        #expect(degraded.health.downLanes.map(\.name) == clones)

        let spare = FleetHost(tartelet: settings(startsOnLaunch: false), tarteletIsRunning: false)
        let unread = FleetInventory(local: true, runners: false)
        let pending = poll(&tracker, spare, listed: stoppedClones, runners: [], inventory: unread, from: 720, to: 720)
        #expect(pending.health.downLanes.map(\.name) == [clones[0]], "GitHub had this runner, and its list is unread")

        // A complete list without the runner retires the lane.
        let recovered = poll(&tracker, spare, listed: stoppedClones, runners: miniRunners, from: 840, to: 840)
        #expect(tracker.downSince.isEmpty)
        #expect(recovered.events.map(\.title) == ["CI fleet back to 2 of 2 runners"])
    }

    @Test func anUnreadRunnerListDoesNotEraseTheRunnerOfASeenClone() {
        var tracker = FleetHealthTracker()
        let serving = FleetHost(tartelet: settings(startsOnLaunch: true), tarteletIsRunning: false)
        let spare = FleetHost(tartelet: settings(startsOnLaunch: false), tarteletIsRunning: false)
        let unread = FleetInventory(local: true, runners: false)

        // Poll 1: GitHub lists the runner of the first clone, and it is offline.
        let runners = miniRunners + [runner(3, clones[0], online: false)]
        let degraded = poll(&tracker, serving, listed: stoppedClones, runners: runners)
        #expect(degraded.health.downLanes.map(\.name) == clones)

        // Poll 2: Tart still lists the stopped clones, but the runner list is unread.
        let seen = poll(&tracker, serving, listed: stoppedClones, runners: [], inventory: unread, from: 720, to: 720)
        #expect(seen.health.downLanes.map(\.name) == clones)

        // Poll 3: the host becomes a spare before a runner list is read.
        let pending = poll(&tracker, spare, listed: stoppedClones, runners: [], inventory: unread, from: 840, to: 840)
        #expect(pending.health.downLanes.map(\.name) == [clones[0]], "GitHub had this runner in poll 1")
        #expect(pending.events.isEmpty, "no recovery while the runner list is unread")

        // Poll 4: a complete list without the runner retires the lane.
        let recovered = poll(&tracker, spare, listed: stoppedClones, runners: miniRunners, from: 960, to: 960)
        #expect(tracker.downSince.isEmpty)
        #expect(recovered.events.map(\.title) == ["CI fleet back to 2 of 2 runners"])
    }

    @Test func aSpareThatTakesOverShowsItsLanes() {
        var tracker = FleetHealthTracker()
        let spare = FleetHost(tartelet: settings(startsOnLaunch: false), tarteletIsRunning: false)
        _ = poll(&tracker, spare, listed: stoppedClones, runners: miniRunners)

        // The takeover runs Tartelet and leaves the launch setting off.
        let serving = FleetHost(tartelet: settings(startsOnLaunch: false), tarteletIsRunning: true)
        let booted = clones.map { TartClient.ListedVM(name: $0, source: "local", running: true) }
        let runners = miniRunners + [runner(3, clones[0]), runner(4, clones[1])]
        let fleet = snapshot(serving, listed: booted, runners: runners)
        #expect(fleet.vms.map(\.name) == clones + miniLanes)
        #expect(fleet.vms.prefix(2).allSatisfy { $0.isLocal && fleet.state(of: $0) == .idle })

        let result = poll(&tracker, serving, listed: booted, runners: runners, from: 720, to: 1320)
        #expect(result.health.badge == "4/4")
        #expect(!result.health.hasPendingFault)
        #expect(result.events.isEmpty)
    }

    @Test func aHostNamesItsRoleAndTheReason() {
        let spare = FleetHost(tartelet: settings(startsOnLaunch: false), tarteletIsRunning: false)
        #expect(spare.title == "Spare host")
        #expect(
            spare.detail
                == "Automatic: Tartelet is quit and does not start VMs on launch. Marge leaves this Mac's VMs out.")
        #expect(spare.note == FleetHost.spareNote)

        let serving = FleetHost(tartelet: settings(startsOnLaunch: false), tarteletIsRunning: true)
        #expect(serving.title == "Fleet host")
        #expect(serving.detail == "Automatic: Tartelet runs. Marge shows this Mac's 2 VMs.")
        #expect(serving.note == nil)

        let quit = FleetHost(tartelet: settings(startsOnLaunch: true), tarteletIsRunning: false)
        #expect(quit.title == "Fleet host")
        #expect(quit.detail?.contains("Marge reports this Mac's VMs as stopped") == true)
        #expect(quit.detail?.hasSuffix("Turn that setting off in Tartelet to make this Mac a spare.") == true)
        #expect(quit.note == nil)

        let none = FleetHost(tartelet: nil, tarteletIsRunning: false)
        #expect(none.title == nil)
        #expect(none.detail == nil)
        #expect(none.note == nil)
    }

    @Test func theSampleSpareKeepsOnlyTheRunnerOnTheOtherHost() {
        #expect(FleetHost.sampleSpare.isSpare)
        let fleet = FleetSnapshot.sampleSpare
        #expect(fleet.vms.map(\.name) == ["mini-runner-1"])
        #expect(!fleet.hasDownLane)
        #expect(fleet.running.isEmpty)
        #expect(fleet.queued.count == 2)
    }

    @Test func settingsKeepTheLaunchSetting() {
        let raw = "virtualMachine=macos-runner-tahoe"
        #expect(TarteletSettings.parse(virtualMachine: raw, count: 2)?.startsOnLaunch == false)
        #expect(TarteletSettings.parse(virtualMachine: raw, count: 2, startsOnLaunch: true)?.startsOnLaunch == true)
    }

    /// The values go into the registration domain, which lives in memory, so the test writes no file.
    @Test func readTakesTheLaunchSettingFromTarteletsDefaults() throws {
        let defaults = try #require(UserDefaults(suiteName: "marge.tests.tartelet.\(UUID().uuidString)"))
        #expect(TarteletSettings.read(from: defaults) == nil)

        defaults.register(defaults: [
            "virtualMachine": "virtualMachine=macos-runner-tahoe", "numberOfVirtualMachines": 2,
        ])
        let unset = TarteletSettings(templateName: "macos-runner-tahoe", count: 2, startsOnLaunch: false)
        #expect(TarteletSettings.read(from: defaults) == unset)

        defaults.register(defaults: ["startVirtualMachinesOnLaunch": true])
        #expect(TarteletSettings.read(from: defaults)?.startsOnLaunch == true)
        defaults.register(defaults: ["startVirtualMachinesOnLaunch": false])
        #expect(TarteletSettings.read(from: defaults)?.startsOnLaunch == false)
    }
}
