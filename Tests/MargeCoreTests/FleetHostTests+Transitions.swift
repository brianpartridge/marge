import Foundation
import Testing

@testable import MargeCore

/// What the health tracker does when a host changes its role, or a list loses a lane.
extension FleetHostTests {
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

    @Test func aHostThatBecomesASpareDropsACloneThatGitHubListed() {
        var tracker = FleetHealthTracker()
        let serving = FleetHost(tartelet: settings(startsOnLaunch: true), tarteletIsRunning: false)
        // GitHub lists the runner of the first clone, and it is offline.
        let runners = miniRunners + [runner(3, clones[0], online: false)]
        let degraded = poll(&tracker, serving, listed: stoppedClones, runners: runners)
        #expect(degraded.health.downLanes.map(\.name) == clones)

        // The host becomes a spare while GitHub's runner list cannot be read. The unread list
        // cannot make a lane of a spare's clone: offline it is left out, and online it is up.
        let spare = FleetHost(tartelet: settings(startsOnLaunch: false), tarteletIsRunning: false)
        let unread = FleetInventory(local: true, runners: false)
        let pending = poll(&tracker, spare, listed: stoppedClones, runners: [], inventory: unread, from: 720, to: 720)
        #expect(tracker.downSince.isEmpty)
        #expect(!pending.health.hasPendingFault)
        #expect(pending.events.isEmpty, "no lane is left, so no runner is up again")

        // The list is read again, and GitHub still has the offline runner.
        let read = poll(&tracker, spare, listed: stoppedClones, runners: runners, from: 840, to: 840)
        #expect(read.health.badge == "2/2")
        #expect(!read.health.hasPendingFault)
        #expect(read.events.isEmpty)
    }

    @Test func aDeletedVMThatGitHubListedStaysUntilACompleteRunnerList() {
        var tracker = FleetHealthTracker()
        // GitHub lists the runner of the VM, and it is offline.
        let runners = miniRunners + [runner(3, "base-1", online: false)]
        let degraded = poll(&tracker, plain, listed: [plainVM], runners: runners)
        #expect(degraded.health.downLanes.map(\.name) == ["base-1"])

        // Tart no longer lists the VM, and GitHub's runner list cannot be read.
        let unread = FleetInventory(local: true, runners: false)
        let pending = poll(&tracker, plain, listed: [], runners: [], inventory: unread, from: 720, to: 720)
        #expect(pending.health.downLanes.map(\.name) == ["base-1"], "GitHub had this runner, and its list is unread")

        // A complete list without the runner retires the lane.
        let recovered = poll(&tracker, plain, listed: [], runners: miniRunners, from: 840, to: 840)
        #expect(tracker.downSince.isEmpty)
        #expect(recovered.events.map(\.title) == ["CI fleet back to 2 of 2 runners"])
    }

    @Test func anUnreadRunnerListDoesNotEraseTheRunnerOfASeenVM() {
        var tracker = FleetHealthTracker()
        let unread = FleetInventory(local: true, runners: false)

        // Poll 1: GitHub lists the runner of the VM, and it is offline.
        let runners = miniRunners + [runner(3, "base-1", online: false)]
        let degraded = poll(&tracker, plain, listed: [plainVM], runners: runners)
        #expect(degraded.health.downLanes.map(\.name) == ["base-1"])

        // Poll 2: Tart still lists the stopped VM, but the runner list is unread.
        let seen = poll(&tracker, plain, listed: [plainVM], runners: [], inventory: unread, from: 720, to: 720)
        #expect(seen.health.downLanes.map(\.name) == ["base-1"])

        // Poll 3: Tart no longer lists the VM, and no runner list is read yet.
        let pending = poll(&tracker, plain, listed: [], runners: [], inventory: unread, from: 840, to: 840)
        #expect(pending.health.downLanes.map(\.name) == ["base-1"], "GitHub had this runner in poll 1")
        #expect(pending.events.isEmpty, "no recovery while the runner list is unread")

        // Poll 4: a complete list without the runner retires the lane.
        let recovered = poll(&tracker, plain, listed: [], runners: miniRunners, from: 960, to: 960)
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
}
