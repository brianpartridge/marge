import Foundation

/// Whether a CI job waits for a runner or runs on one.
public enum FleetJobStatus: String, Sendable, Codable {
    case queued
    case inProgress
}

/// A GitHub Actions job that targets the self-hosted fleet.
public struct FleetJob: Hashable, Sendable, Codable, Identifiable {
    public let id: Int
    /// `owner/repository`.
    public let repositoryName: String
    public let workflowName: String
    public let name: String
    /// The run's trigger: `pull_request`, `push`, `merge_group`, and so on.
    public let event: String
    public let headBranch: String?
    public let pullRequestNumbers: [Int]
    public let status: FleetJobStatus
    /// The runner's name while the job runs. Tartelet names runners after their VMs.
    public let runnerName: String?
    /// When the job started, or when it joined the queue.
    public let since: Date?
    public let url: URL

    public init(
        id: Int,
        repositoryName: String,
        workflowName: String,
        name: String,
        event: String,
        headBranch: String?,
        pullRequestNumbers: [Int],
        status: FleetJobStatus,
        runnerName: String?,
        since: Date?,
        url: URL
    ) {
        self.id = id
        self.repositoryName = repositoryName
        self.workflowName = workflowName
        self.name = name
        self.event = event
        self.headBranch = headBranch
        self.pullRequestNumbers = pullRequestNumbers
        self.status = status
        self.runnerName = runnerName
        self.since = since
        self.url = url
    }

    /// `Tests › Build (merge queue #643)`, for tooltips and the dump.
    public var summary: String {
        var text = "\(workflowName) › \(name)"
        switch event {
        case "merge_group":
            text += " (merge queue"
            if let branch = headBranch, let number = FleetJob.queuePullRequestNumber(in: branch) {
                text += " #\(number)"
            }
            text += ")"
        case "pull_request":
            if let number = pullRequestNumbers.first {
                text += " (#\(number))"
            }
        default:
            if let branch = headBranch {
                text += " (\(event) on \(branch))"
            }
        }
        return text
    }

    /// The pull request number in a merge queue branch, `gh-readonly-queue/main/pr-643-<sha>`.
    static func queuePullRequestNumber(in branch: String) -> Int? {
        guard let range = branch.range(of: "/pr-") else { return nil }
        let digits = branch[range.upperBound...].prefix { $0.isNumber }
        return Int(digits)
    }
}

/// One virtual machine of the fleet, as Tart reports it.
public struct FleetVM: Hashable, Sendable, Codable, Identifiable {
    public var id: String { name }
    public let name: String
    public let isRunning: Bool

    public init(name: String, isRunning: Bool) {
        self.name = name
        self.isRunning = isRunning
    }
}

/// The fleet's virtual machines and the jobs that run on them or wait for them.
public struct FleetSnapshot: Hashable, Sendable {
    public let vms: [FleetVM]
    public let jobs: [FleetJob]
    public let fetchedAt: Date
    /// Forecasts keyed by job id, from `FleetForecast`. Empty without duration history.
    public private(set) var estimates: [Int: JobEstimate]

    public init(vms: [FleetVM], jobs: [FleetJob], fetchedAt: Date = .now, durations: JobDurations = .empty) {
        self.vms = vms
        self.jobs = jobs
        self.fetchedAt = fetchedAt
        self.estimates = [:]
        self.estimates = FleetForecast.estimates(for: self, durations: durations, now: fetchedAt)
    }

    public func estimate(for job: FleetJob) -> JobEstimate? { estimates[job.id] }

    /// Seconds until a runner is free for the next job, from the forecast of the oldest queued job.
    public var nextRunnerIn: TimeInterval? {
        queued.first.flatMap { estimates[$0.id]?.startsIn }
    }

    public var running: [FleetJob] { jobs.filter { $0.status == .inProgress } }

    /// Oldest first, which is the order GitHub serves them.
    public var queued: [FleetJob] {
        jobs.filter { $0.status == .queued }.sorted { ($0.since ?? .distantPast) < ($1.since ?? .distantPast) }
    }

    /// The job running on the VM, if any.
    public func job(on vm: FleetVM) -> FleetJob? {
        running.first { $0.runnerName == vm.name }
    }

    /// VMs with a job on them.
    public var busyCount: Int { vms.count { job(on: $0) != nil } }

    /// Running jobs whose runner is not one of the fleet's VMs.
    public var elsewhere: [FleetJob] {
        let names = Set(vms.map(\.name))
        return running.filter { $0.runnerName.map { !names.contains($0) } ?? true }
    }

    /// `2/2 busy · 4 queued`, or the job counts alone without a VM list.
    public var summary: String {
        var parts: [String] = []
        if vms.isEmpty {
            parts.append("\(running.count) running")
        } else {
            parts.append("\(busyCount)/\(vms.count) busy")
        }
        if !queued.isEmpty {
            parts.append("\(queued.count) queued")
        }
        return parts.joined(separator: " · ")
    }
}

extension FleetSnapshot {
    /// A sample fleet: two VMs, both busy, with a short backlog.
    public static let sample: FleetSnapshot = {
        let base = URL(string: "https://github.com/example/widgets/actions/runs/1/job/")!
        let queueBranch = "gh-readonly-queue/main/pr-98-abc"
        let jobs = [
            FleetJob(
                id: 1, repositoryName: "example/widgets", workflowName: "Tests", name: "Build & unit tests (macOS)",
                event: "merge_group", headBranch: queueBranch, pullRequestNumbers: [], status: .inProgress,
                runnerName: "macos-runner-1", since: .now.addingTimeInterval(-380), url: base.appending(path: "1")),
            FleetJob(
                id: 2, repositoryName: "example/widgets", workflowName: "Tests", name: "Build & unit tests (iOS)",
                event: "pull_request", headBranch: "feature/retry", pullRequestNumbers: [101], status: .inProgress,
                runnerName: "macos-runner-2", since: .now.addingTimeInterval(-120), url: base.appending(path: "2")),
            FleetJob(
                id: 3, repositoryName: "example/widgets", workflowName: "Tests", name: "Build & unit tests (iOS)",
                event: "merge_group", headBranch: queueBranch, pullRequestNumbers: [], status: .queued,
                runnerName: nil, since: .now.addingTimeInterval(-380), url: base.appending(path: "3")),
            FleetJob(
                id: 4, repositoryName: "example/widgets", workflowName: "Tests", name: "Build & unit tests (macOS)",
                event: "push", headBranch: "main", pullRequestNumbers: [], status: .queued,
                runnerName: nil, since: .now.addingTimeInterval(-200), url: base.appending(path: "4")),
        ]
        var durations = JobDurations()
        for (name, minutes) in [("Build & unit tests (macOS)", 12.0), ("Build & unit tests (iOS)", 9.0)] {
            durations.record(repository: "example/widgets", workflow: "Tests", job: name, duration: minutes * 60)
        }
        return FleetSnapshot(
            vms: [FleetVM(name: "macos-runner-1", isRunning: true), FleetVM(name: "macos-runner-2", isRunning: true)],
            jobs: jobs,
            durations: durations
        )
    }()
}
