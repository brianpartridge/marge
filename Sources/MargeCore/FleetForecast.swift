import Foundation

/// Typical run times of the fleet's jobs, from recent completed runs.
///
/// Keyed by repository, workflow, and job name. A job without its own history
/// falls back to the median of every known job.
public struct JobDurations: Hashable, Sendable, Codable {
    public static let empty = JobDurations()
    /// Samples kept per job, newest last.
    public static let sampleLimit = 10

    public private(set) var samples: [String: [TimeInterval]]

    public init(samples: [String: [TimeInterval]] = [:]) {
        self.samples = samples
    }

    public static func key(repository: String, workflow: String, job: String) -> String {
        "\(repository)|\(workflow)|\(job)"
    }

    public mutating func record(repository: String, workflow: String, job: String, duration: TimeInterval) {
        let key = Self.key(repository: repository, workflow: workflow, job: job)
        var list = samples[key] ?? []
        list.append(duration)
        samples[key] = Array(list.suffix(Self.sampleLimit))
    }

    /// The typical run time of the job, or nil with no history at all.
    public func expected(for job: FleetJob) -> TimeInterval? {
        let key = Self.key(repository: job.repositoryName, workflow: job.workflowName, job: job.name)
        if let own = Self.median(samples[key] ?? []) {
            return own
        }
        return Self.median(samples.values.flatMap { $0 })
    }

    public var isEmpty: Bool { samples.isEmpty }

    static func median(_ values: [TimeInterval]) -> TimeInterval? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}

/// What the forecast says about one job.
public struct JobEstimate: Hashable, Sendable {
    /// The typical run time.
    public let expected: TimeInterval
    /// Seconds until a runner is free for a queued job. Zero for a running one.
    public let startsIn: TimeInterval
    /// Seconds until the job finishes. Zero when it runs past its typical time.
    public let finishesIn: TimeInterval

    public init(expected: TimeInterval, startsIn: TimeInterval, finishesIn: TimeInterval) {
        self.expected = expected
        self.startsIn = startsIn
        self.finishesIn = finishesIn
    }
}

/// Simulates the fleet: each queued job, oldest first, takes the first lane to free up.
public enum FleetForecast {
    /// The least a running job is assumed to still need, so an overdue job does not free a lane at once.
    static let minimumRemaining: TimeInterval = 30

    /// Estimates keyed by job id. Empty without any duration history.
    public static func estimates(
        for fleet: FleetSnapshot,
        durations: JobDurations,
        now: Date = .now
    ) -> [Int: JobEstimate] {
        guard !durations.isEmpty else { return [:] }
        var result: [Int: JobEstimate] = [:]
        var lanes: [TimeInterval] = []

        for job in fleet.running {
            let expected = durations.expected(for: job) ?? 0
            let elapsed = job.since.map { now.timeIntervalSince($0) } ?? 0
            let remaining = max(expected - elapsed, 0)
            result[job.id] = JobEstimate(expected: expected, startsIn: 0, finishesIn: remaining)
            lanes.append(max(remaining, minimumRemaining))
        }
        // Idle VMs are free now. A VM that starts, or a runner busy outside the watched
        // repositories, frees up soon. Without a VM list the running jobs are the whole capacity.
        for vm in fleet.vms {
            switch fleet.state(of: vm) {
            case .idle: lanes.append(0)
            case .starting, .busy: lanes.append(minimumRemaining)
            default: break
            }
        }
        if lanes.isEmpty {
            lanes = [0]
        }

        for job in fleet.queued {
            let expected = durations.expected(for: job) ?? 0
            let lane = lanes.indices.min { lanes[$0] < lanes[$1] }!
            let startsIn = lanes[lane]
            result[job.id] = JobEstimate(expected: expected, startsIn: startsIn, finishesIn: startsIn + expected)
            lanes[lane] = startsIn + expected
        }
        return result
    }
}
