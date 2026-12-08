import Foundation
import Testing

@testable import MargeCore

@Suite("Fleet health")
struct FleetHealthTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let url = URL(string: "https://github.com/o/r/actions")!

    private func snapshot(running: [String: Bool]) -> FleetSnapshot {
        let vms = running.keys.sorted().map { FleetVM(name: $0, isRunning: running[$0]!) }
        return FleetSnapshot(vms: vms, jobs: [], fetchedAt: start)
    }

    private let halfDown = ["vm-1": false, "vm-2": true]
    private let allUp = ["vm-1": true, "vm-2": true]

    @Test func aShortRecycleGapIsNotAFault() {
        var tracker = FleetHealthTracker()
        let first = tracker.update(snapshot: snapshot(running: halfDown), tarteletRunning: true, now: start)
        #expect(!first.isDegraded)
        #expect(tracker.downSince["vm-1"] == start)
        let back = tracker.update(snapshot: snapshot(running: allUp), tarteletRunning: true, now: start + 30)
        #expect(!back.isDegraded)
        #expect(tracker.downSince.isEmpty)
    }

    @Test func aLaneDownPastTheThresholdDegradesTheFleet() {
        var tracker = FleetHealthTracker()
        _ = tracker.update(snapshot: snapshot(running: halfDown), tarteletRunning: true, now: start)
        _ = tracker.update(snapshot: snapshot(running: halfDown), tarteletRunning: true, now: start + 150)
        let early = tracker.update(snapshot: snapshot(running: halfDown), tarteletRunning: true, now: start + 299)
        #expect(!early.isDegraded)
        let late = tracker.update(snapshot: snapshot(running: halfDown), tarteletRunning: true, now: start + 300)
        #expect(late.isDegraded)
        #expect(late.badge == "1/2")
        #expect(late.downLanes == [FleetHealth.DownLane(name: "vm-1", since: start)])
        #expect(late.problems(now: start + 3600) == ["vm-1 down for 1 h"])
    }

    @Test func tarteletMissingPastTheThresholdDegradesTheFleet() {
        var tracker = FleetHealthTracker()
        _ = tracker.update(snapshot: snapshot(running: allUp), tarteletRunning: false, now: start)
        _ = tracker.update(snapshot: snapshot(running: allUp), tarteletRunning: false, now: start + 300)
        let late = tracker.update(snapshot: snapshot(running: allUp), tarteletRunning: false, now: start + 600)
        #expect(late.isDegraded)
        #expect(late.badge == "2/2")
        #expect(late.problems(now: start + 600) == ["Tartelet not running for 10 min"])
    }

    @Test func tarteletWithoutSettingsSaysNothing() {
        var tracker = FleetHealthTracker()
        _ = tracker.update(snapshot: snapshot(running: allUp), tarteletRunning: nil, now: start)
        let late = tracker.update(snapshot: snapshot(running: allUp), tarteletRunning: nil, now: start + 600)
        #expect(!late.isDegraded)
    }

    @Test func aGapBetweenPollsStartsTheClocksAgain() {
        var tracker = FleetHealthTracker()
        _ = tracker.update(snapshot: snapshot(running: halfDown), tarteletRunning: false, now: start)
        let afterSleep = tracker.update(
            snapshot: snapshot(running: halfDown), tarteletRunning: false, now: start + 8 * 3600)
        #expect(!afterSleep.isDegraded)
        #expect(tracker.downSince["vm-1"] == start + 8 * 3600)
        #expect(tracker.tarteletMissingSince == start + 8 * 3600)
    }

    /// Polls the tracker every two minutes from `from` to `to`, and returns the events it posts.
    private func poll(
        _ tracker: inout FleetHealthTracker, _ running: [String: Bool], from: TimeInterval, to: TimeInterval,
        complete: Bool = true
    ) -> [NotificationEvent] {
        var events: [NotificationEvent] = []
        for offset in stride(from: from, through: to, by: 120) {
            let now = start + offset
            let health = tracker.update(
                snapshot: snapshot(running: running), tarteletRunning: true,
                inventory: complete ? .complete : .unread, now: now)
            if let event = tracker.notification(for: health, url: url, now: now) {
                events.append(event)
            }
        }
        return events
    }

    @Test func aWakeWithTheLaneStillDownPostsNoRecovery() {
        var tracker = FleetHealthTracker()
        let degraded = poll(&tracker, halfDown, from: 0, to: 600)
        #expect(degraded.map(\.title) == ["CI fleet at 1 of 2 runners"])
        let afterSleep = poll(&tracker, halfDown, from: 8 * 3600, to: 8 * 3600 + 600)
        #expect(afterSleep.isEmpty)
        let recovered = poll(&tracker, allUp, from: 8 * 3600 + 720, to: 8 * 3600 + 720)
        #expect(recovered.map(\.title) == ["CI fleet back to 2 of 2 runners"])
    }

    @Test func aFailedReadKeepsTheDownLanes() {
        var tracker = FleetHealthTracker()
        _ = poll(&tracker, halfDown, from: 0, to: 600)
        let unseen = ["vm-2": true]
        let events = poll(&tracker, unseen, from: 720, to: 1200, complete: false)
        #expect(events.isEmpty)
        let health = tracker.update(
            snapshot: snapshot(running: unseen), tarteletRunning: true, inventory: .unread, now: start + 1320)
        #expect(health.badge == "1/2")
        #expect(health.downLanes.map(\.name) == ["vm-1"])
    }

    /// A stopped VM of this Mac and an offline runner on another host, then a poll that sees neither.
    private func unseenDownLanes(with inventory: FleetInventory) -> [String] {
        var tracker = FleetHealthTracker()
        let vms = [
            FleetVM(name: "vm-1", isRunning: false),
            FleetVM(name: "other-1", isRunning: false, isLocal: false, isOnline: false),
        ]
        let down = FleetSnapshot(vms: vms, jobs: [], hasRunnerList: true, fetchedAt: start)
        for offset in stride(from: 0.0, through: 600, by: 120) {
            _ = tracker.update(snapshot: down, tarteletRunning: true, now: start + offset)
        }
        let empty = FleetSnapshot(vms: [], jobs: [], fetchedAt: start)
        let health = tracker.update(snapshot: empty, tarteletRunning: true, inventory: inventory, now: start + 720)
        return health.downLanes.map(\.name)
    }

    @Test func anUnseenLaneStaysDownOnlyWhenItsOwnListIsUnread() {
        #expect(unseenDownLanes(with: .complete).isEmpty)
        #expect(unseenDownLanes(with: .unread) == ["other-1", "vm-1"])
        #expect(unseenDownLanes(with: FleetInventory(local: false, runners: true)) == ["vm-1"])
        #expect(unseenDownLanes(with: FleetInventory(local: true, runners: false)) == ["other-1"])
    }

    @Test func aCompleteReadForgetsALaneThatIsGone() {
        var tracker = FleetHealthTracker()
        _ = poll(&tracker, halfDown, from: 0, to: 600)
        let events = poll(&tracker, ["vm-2": true], from: 720, to: 720)
        #expect(events.map(\.title) == ["CI fleet back to 1 of 1 runners"])
    }

    @Test func aWakeWithAFailedReadKeepsTheUnseenLanePending() {
        var tracker = FleetHealthTracker()
        _ = poll(&tracker, halfDown, from: 0, to: 600)
        let afterSleep = poll(&tracker, ["vm-2": true], from: 8 * 3600, to: 8 * 3600, complete: false)
        #expect(afterSleep.isEmpty)
        #expect(tracker.downSince["vm-1"] == start + 8 * 3600)
    }

    @Test func laneDownTimeIgnoresTarteletDownTime() {
        let health = FleetHealth(
            laneCount: 2, downLanes: [.init(name: "vm-1", since: start + 7200)], tarteletMissingSince: start)
        #expect(health.lanesDownSince == start + 7200)
    }

    @Test func resetForgetsTheDownTimes() {
        var tracker = FleetHealthTracker()
        _ = tracker.update(snapshot: snapshot(running: halfDown), tarteletRunning: false, now: start)
        tracker.reset()
        #expect(tracker.downSince.isEmpty)
        #expect(tracker.tarteletMissingSince == nil)
    }

    @Test func notifiesWhenTheFleetDegrades() throws {
        let degraded = FleetHealth(laneCount: 2, downLanes: [.init(name: "vm-1", since: start)])
        let event = try #require(degraded.notification(after: .healthy, url: url, now: start + 300))
        #expect(event.kind == .fleetHealth)
        #expect(event.title == "CI fleet at 1 of 2 runners")
        #expect(event.body == "vm-1 down for 5 min")
        #expect(event.identifier == "fleetHealth")
    }

    @Test func aLongerFaultPostsNothing() {
        let degraded = FleetHealth(laneCount: 2, downLanes: [.init(name: "vm-1", since: start)])
        #expect(degraded.notification(after: degraded, url: url, now: start + 3600) == nil)
    }

    @Test func anotherFaultPostsAgain() throws {
        let one = FleetHealth(laneCount: 2, downLanes: [.init(name: "vm-1", since: start)])
        let two = FleetHealth(
            laneCount: 2, downLanes: [.init(name: "vm-1", since: start), .init(name: "vm-2", since: start + 60)])
        let event = try #require(two.notification(after: one, url: url, now: start + 600))
        #expect(event.title == "CI fleet at 0 of 2 runners")
    }

    @Test func notifiesWhenTheFleetRecovers() throws {
        let degraded = FleetHealth(laneCount: 2, downLanes: [.init(name: "vm-1", since: start)])
        let healthy = FleetHealth(laneCount: 2)
        let event = try #require(healthy.notification(after: degraded, url: url, now: start + 900))
        #expect(event.title == "CI fleet back to 2 of 2 runners")
        #expect(healthy.notification(after: healthy, url: url, now: start) == nil)
    }

    @Test func theSettingTurnsFleetNotificationsOff() {
        #expect(NotificationSettings().allows(.fleetHealth))
        #expect(!NotificationSettings(fleetHealth: false).allows(.fleetHealth))
    }
}
