import Foundation

/// Remembers since when each fleet lane is down, so a short gap does not count as a fault.
///
/// Tartelet recycles a lane in a few seconds: it stops the VM, deletes it, and starts a
/// fresh clone. A poll can see the lane stopped in that gap. A lane counts as down only
/// after it stays down for `threshold`. The times live in memory, so a relaunch starts
/// the clocks again. So does a gap between polls longer than `threshold`, such as a sleep:
/// Marge did not see the lane in that time, so it cannot say the lane stayed down.
public struct FleetHealthTracker: Hashable, Sendable {
    /// Five minutes: far longer than a recycle, far shorter than a stuck lane.
    public static let defaultThreshold: TimeInterval = 300

    public let threshold: TimeInterval
    /// When each down lane was first seen down, by lane name.
    public private(set) var downSince: [String: Date] = [:]
    /// When Tartelet was first seen not running. Nil while it runs or is not set up.
    public private(set) var tarteletMissingSince: Date?
    /// The time of the last poll.
    public private(set) var lastUpdate: Date?

    public init(threshold: TimeInterval = FleetHealthTracker.defaultThreshold) {
        self.threshold = threshold
    }

    /// Records one poll and returns the health it gives.
    ///
    /// - Parameter tarteletRunning: nil when Tartelet is not set up on this Mac, so its absence says nothing.
    public mutating func update(snapshot: FleetSnapshot, tarteletRunning: Bool?, now: Date) -> FleetHealth {
        if let lastUpdate, now.timeIntervalSince(lastUpdate) > threshold {
            reset()
        }
        lastUpdate = now
        var next: [String: Date] = [:]
        for vm in snapshot.vms where snapshot.state(of: vm).isDown {
            next[vm.name] = downSince[vm.name] ?? now
        }
        downSince = next
        if tarteletRunning == false {
            tarteletMissingSince = tarteletMissingSince ?? now
        } else {
            tarteletMissingSince = nil
        }
        return health(laneNames: snapshot.vms.map(\.name), now: now)
    }

    /// Forgets every lane, for a fleet poll that stops or restarts.
    public mutating func reset() {
        downSince = [:]
        tarteletMissingSince = nil
        lastUpdate = nil
    }

    func health(laneNames: [String], now: Date) -> FleetHealth {
        let down = laneNames.compactMap { name -> FleetHealth.DownLane? in
            guard let since = downSince[name], now.timeIntervalSince(since) >= threshold else { return nil }
            return FleetHealth.DownLane(name: name, since: since)
        }
        let missing = tarteletMissingSince.flatMap { now.timeIntervalSince($0) >= threshold ? $0 : nil }
        return FleetHealth(laneCount: laneNames.count, downLanes: down, tarteletMissingSince: missing)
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

    public init(laneCount: Int, downLanes: [DownLane] = [], tarteletMissingSince: Date? = nil) {
        self.laneCount = laneCount
        self.downLanes = downLanes
        self.tarteletMissingSince = tarteletMissingSince
    }

    public static let healthy = FleetHealth(laneCount: 0)

    /// True when a lane is down past the threshold, or Tartelet does not run.
    public var isDegraded: Bool { !downLanes.isEmpty || tarteletMissingSince != nil }

    public var upCount: Int { laneCount - downLanes.count }

    /// `1/2`, the lanes up of all lanes.
    public var badge: String { "\(upCount)/\(laneCount)" }

    /// The earliest time a current fault started.
    public var downSince: Date? {
        (downLanes.map(\.since) + [tarteletMissingSince].compactMap { $0 }).min()
    }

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
    /// fleet recovers. A fault that only lasts longer posts nothing.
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
        guard before.isDegraded else { return nil }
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
