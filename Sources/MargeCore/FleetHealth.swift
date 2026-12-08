import Foundation

/// Which of the fleet's lists a poll could read: this Mac's VM list and GitHub's runner lists.
public struct FleetInventory: Hashable, Sendable {
    /// False when `tart list` failed. A spare host and a Mac without tart have no local list to miss.
    public var isLocalComplete: Bool
    /// False when a runner list that could hold fleet runners was not read.
    public var isRunnersComplete: Bool

    public init(local: Bool, runners: Bool) {
        self.isLocalComplete = local
        self.isRunnersComplete = runners
    }

    /// Both lists were read.
    public static let complete = FleetInventory(local: true, runners: true)
    /// Neither list was read.
    public static let unread = FleetInventory(local: false, runners: false)

    public var isComplete: Bool { isLocalComplete && isRunnersComplete }
}

/// Remembers since when each fleet lane is down, so a short gap does not count as a fault.
///
/// Tartelet recycles a lane in a few seconds: it stops the VM, deletes it, and starts a
/// fresh clone. A poll can see the lane stopped in that gap. A lane counts as down only
/// after it stays down for `threshold`. The times live in memory, so a relaunch starts
/// the clocks again. So does a gap between polls longer than `threshold`, such as a sleep:
/// Marge did not see the lane in that time, so it cannot say the lane stayed down.
///
/// The tracker also keeps the health that the last notification compared against, so a
/// restarted clock or a failed read never looks like a recovery.
public struct FleetHealthTracker: Hashable, Sendable {
    /// Five minutes: far longer than a recycle, far shorter than a stuck lane.
    public static let defaultThreshold: TimeInterval = 300

    public let threshold: TimeInterval
    /// When each down lane was first seen down, by lane name.
    public private(set) var downSince: [String: Date] = [:]
    /// Which lists had each down lane when a poll last saw it, by lane name.
    private var downSources: [String: LaneSources] = [:]
    /// When Tartelet was first seen not running. Nil while it runs, is not set up, or is out of service.
    public private(set) var tarteletMissingSince: Date?
    /// The time of the last poll.
    public private(set) var lastUpdate: Date?
    /// The health the last notification decision used. A pending fault leaves it as it is.
    public private(set) var notifiedHealth = FleetHealth.healthy

    public init(threshold: TimeInterval = FleetHealthTracker.defaultThreshold) {
        self.threshold = threshold
    }

    /// Records one poll and returns the health it gives.
    ///
    /// - Parameters:
    ///   - tarteletRunning: nil when Tartelet is not set up on this Mac, or this Mac is a spare
    ///     host (`FleetHost`), so its absence says nothing.
    ///   - inventory: which lists the poll could read. A down lane that is missing from the poll
    ///     stays down only when a list that had it could not be read: the poll did not see it.
    ///     A lane from a list that was read and no longer has it is gone, such as the VMs of a
    ///     host that became a spare.
    ///   - outOfService: the names of a spare host's clones (`FleetHost.spareCloneNames`). A
    ///     missing lane with such a name never stays down, also when a list is unread: an
    ///     offline runner with that name is left out, and an online one is not down.
    public mutating func update(
        snapshot: FleetSnapshot,
        tarteletRunning: Bool?,
        inventory: FleetInventory = .complete,
        outOfService: Set<String> = [],
        now: Date
    ) -> FleetHealth {
        if let lastUpdate, now.timeIntervalSince(lastUpdate) > threshold {
            restartClocks(at: now)
        }
        lastUpdate = now
        var laneNames = snapshot.vms.map(\.name)
        var next: [String: Date] = [:]
        var nextSources: [String: LaneSources] = [:]
        for vm in snapshot.vms where snapshot.state(of: vm).isDown {
            next[vm.name] = downSince[vm.name] ?? now
            // A list that had the lane and is unread in this poll can still have it, so that
            // source stays. A lane seen only in the local list keeps its runner source.
            let unread = downSources[vm.name]?.unread(in: inventory) ?? .none
            nextSources[vm.name] = LaneSources(
                isLocal: vm.isLocal || unread.isLocal, isListed: vm.isOnline != nil || unread.isListed)
        }
        if !inventory.isComplete {
            // The poll saw the first set. An unread list cannot make a lane of the second set.
            let settled = Set(laneNames).union(outOfService)
            for (name, since) in downSince.sorted(by: { $0.key < $1.key }) where !settled.contains(name) {
                // Only the lists that could not be read can still have the lane.
                let unread = (downSources[name] ?? .both).unread(in: inventory)
                guard unread != .none else { continue }
                next[name] = since
                nextSources[name] = unread
                laneNames.append(name)
            }
        }
        downSince = next
        downSources = nextSources
        if tarteletRunning == false {
            tarteletMissingSince = tarteletMissingSince ?? now
        } else {
            tarteletMissingSince = nil
        }
        return health(laneNames: laneNames, now: now)
    }

    /// The notification for a poll's health, measured against the last health that counted.
    ///
    /// A fault still inside the threshold decides nothing: it posts no recovery and keeps the
    /// baseline. So a restarted clock after a sleep, with the lane still down, stays quiet.
    public mutating func notification(for health: FleetHealth, url: URL, now: Date) -> NotificationEvent? {
        guard health.isDegraded || !health.hasPendingFault else { return nil }
        let event = health.notification(after: notifiedHealth, url: url, now: now)
        notifiedHealth = health
        return event
    }

    /// Forgets every lane and the notification baseline, for a fleet poll that stops or restarts.
    public mutating func reset() {
        downSince = [:]
        downSources = [:]
        tarteletMissingSince = nil
        lastUpdate = nil
        notifiedHealth = .healthy
    }

    /// Starts every down lane's clock again at `now`, and keeps the lane names, so a lane
    /// that the next poll does not see stays pending until a complete poll confirms it.
    private mutating func restartClocks(at now: Date) {
        downSince = downSince.mapValues { _ in now }
        tarteletMissingSince = nil
    }

    func health(laneNames: [String], now: Date) -> FleetHealth {
        let down = laneNames.compactMap { name -> FleetHealth.DownLane? in
            guard let since = downSince[name], now.timeIntervalSince(since) >= threshold else { return nil }
            return FleetHealth.DownLane(name: name, since: since)
        }
        let missing = tarteletMissingSince.flatMap { now.timeIntervalSince($0) >= threshold ? $0 : nil }
        return FleetHealth(
            laneCount: laneNames.count,
            downLanes: down,
            tarteletMissingSince: missing,
            hasPendingFault: !downSince.isEmpty || tarteletMissingSince != nil
        )
    }
}

/// The lists that had a down lane: this Mac's VM list, GitHub's runner lists, or both.
private struct LaneSources: Hashable, Sendable {
    var isLocal: Bool
    var isListed: Bool

    static let both = LaneSources(isLocal: true, isListed: true)
    static let none = LaneSources(isLocal: false, isListed: false)

    /// The sources that a poll with this inventory could not read.
    func unread(in inventory: FleetInventory) -> LaneSources {
        LaneSources(
            isLocal: isLocal && !inventory.isLocalComplete,
            isListed: isListed && !inventory.isRunnersComplete)
    }
}

/// Whether the fleet runs at full size: the lanes down past the threshold, and Tartelet.
public struct FleetHealth: Hashable, Sendable {
    public struct DownLane: Hashable, Sendable {
        public let name: String
        public let since: Date

        public init(name: String, since: Date) {
            self.name = name
            self.since = since
        }
    }

    public let laneCount: Int
    /// The lanes down longer than the threshold, in lane order.
    public let downLanes: [DownLane]
    /// Set when Tartelet is not running for longer than the threshold.
    public let tarteletMissingSince: Date?
    /// True when any lane is down or Tartelet is missing, also inside the threshold.
    public let hasPendingFault: Bool

    public init(
        laneCount: Int,
        downLanes: [DownLane] = [],
        tarteletMissingSince: Date? = nil,
        hasPendingFault: Bool? = nil
    ) {
        self.laneCount = laneCount
        self.downLanes = downLanes
        self.tarteletMissingSince = tarteletMissingSince
        self.hasPendingFault = hasPendingFault ?? (!downLanes.isEmpty || tarteletMissingSince != nil)
    }

    public static let healthy = FleetHealth(laneCount: 0)

    /// True when a lane is down past the threshold, or Tartelet does not run.
    public var isDegraded: Bool { !downLanes.isEmpty || tarteletMissingSince != nil }

    public var upCount: Int { laneCount - downLanes.count }

    /// `1/2`, the lanes up of all lanes.
    public var badge: String { "\(upCount)/\(laneCount)" }

    /// The earliest time a down lane went down.
    public var lanesDownSince: Date? { downLanes.map(\.since).min() }

    /// One line per fault, with its duration at `now`.
    public func problems(now: Date) -> [String] {
        var lines: [String] = []
        if let since = tarteletMissingSince {
            lines.append("Tartelet not running for \(FleetHealth.duration(now.timeIntervalSince(since)))")
        }
        for lane in downLanes {
            lines.append("\(lane.name) down for \(FleetHealth.duration(now.timeIntervalSince(lane.since)))")
        }
        return lines
    }

    /// The notification for a change from `before` to this health, if any.
    ///
    /// It posts when the fleet becomes degraded, when another fault joins, and when the
    /// fleet recovers. A fault that only lasts longer posts nothing. Faults that go because
    /// no lane is left post nothing either: a spare host with an unread runner list has no
    /// runner that is "up again".
    public func notification(after before: FleetHealth, url: URL, now: Date) -> NotificationEvent? {
        let identifier = NotificationKind.fleetHealth.rawValue
        if isDegraded {
            let newLanes = Set(downLanes.map(\.name)).subtracting(before.downLanes.map(\.name))
            let newlyMissing = tarteletMissingSince != nil && before.tarteletMissingSince == nil
            guard !newLanes.isEmpty || newlyMissing else { return nil }
            return NotificationEvent(
                kind: .fleetHealth,
                title: "CI fleet at \(upCount) of \(laneCount) runners",
                body: problems(now: now).joined(separator: "\n"),
                url: url,
                identifier: identifier
            )
        }
        guard before.isDegraded, laneCount > 0 else { return nil }
        return NotificationEvent(
            kind: .fleetHealth,
            title: "CI fleet back to \(upCount) of \(laneCount) runners",
            body: "Every runner is up again.",
            url: url,
            identifier: identifier
        )
    }

    /// `45 s`, `7 min`, or `1 h 5 min`.
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds.rounded()), 0)
        if total < 60 { return "\(total) s" }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }
}
