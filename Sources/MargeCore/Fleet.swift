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

/// A self-hosted runner as GitHub lists it, on this Mac or on another host.
public struct FleetRunner: Hashable, Sendable, Codable, Identifiable {
    public let id: Int
    public let name: String
    public let isOnline: Bool
    public let isBusy: Bool
    public let labels: [String]
    /// Where GitHub listed it: `organization <org>` or `repository <owner/repo>`.
    public let scope: String

    public init(id: Int, name: String, isOnline: Bool, isBusy: Bool, labels: [String], scope: String) {
        self.id = id
        self.name = name
        self.isOnline = isOnline
        self.isBusy = isBusy
        self.labels = labels
        self.scope = scope
    }
}

/// One lane of the fleet: a VM that Tart lists on this Mac, a runner that GitHub lists, or both.
public struct FleetVM: Hashable, Sendable, Codable, Identifiable {
    public var id: String { name }
    public let name: String
    /// True when Tart reports the VM booted, or GitHub reports the runner online.
    public let isRunning: Bool
    /// True when Tart lists the VM on this Mac.
    public let isLocal: Bool
    /// GitHub's runner status, or nil when GitHub lists no runner with this name.
    public let isOnline: Bool?
    /// True when GitHub reports the runner busy.
    public let isBusy: Bool

    public init(name: String, isRunning: Bool, isLocal: Bool = true, isOnline: Bool? = nil, isBusy: Bool = false) {
        self.name = name
        self.isRunning = isRunning
        self.isLocal = isLocal
        self.isOnline = isOnline
        self.isBusy = isBusy
    }

    /// The local VMs first, each joined with its GitHub runner by name, then the other runners by name.
    public static func merge(local: [FleetVM], runners: [FleetRunner]) -> [FleetVM] {
        let byName = Dictionary(runners.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var lanes = local.map { vm in
            let runner = byName[vm.name]
            return FleetVM(
                name: vm.name, isRunning: vm.isRunning || runner?.isOnline == true, isLocal: true,
                isOnline: runner?.isOnline, isBusy: runner?.isBusy ?? false)
        }
        var seen = Set(local.map(\.name))
        for runner in runners.sorted(by: { $0.name < $1.name }) where seen.insert(runner.name).inserted {
            lanes.append(
                FleetVM(
                    name: runner.name, isRunning: runner.isOnline, isLocal: false, isOnline: runner.isOnline,
                    isBusy: runner.isBusy))
        }
        return lanes
    }
}

/// What a lane does right now.
public enum LaneState: Hashable, Sendable {
    /// A watched job runs on it.
    case running(FleetJob)
    /// GitHub reports it busy with a job outside the watched repositories.
    case busy
    /// Up, with no job.
    case idle
    /// The VM is booted, but its runner is not registered with GitHub yet.
    case starting
    /// A local VM that is not running.
    case stopped
    /// A runner on another host that GitHub reports offline.
    case offline

    public var job: FleetJob? {
        if case .running(let job) = self { return job }
        return nil
    }

    /// True when the lane does work.
    public var isBusy: Bool {
        switch self {
        case .running, .busy: true
        default: false
        }
    }

    /// True when the lane cannot take a job.
    public var isDown: Bool {
        self == .stopped || self == .offline
    }

    /// The word on the lane line.
    public var title: String {
        switch self {
        case .running: "running"
        case .busy: "busy"
        case .idle: "idle"
        case .starting: "starting"
        case .stopped: "stopped"
        case .offline: "offline"
        }
    }

    /// The tooltip's explanation.
    public var detail: String {
        switch self {
        case .running(let job): "runs \(job.summary)"
        case .busy: "busy with a job outside your pull request repositories"
        case .idle: "up, no job"
        case .starting: "booted, runner not registered with GitHub yet"
        case .stopped: "not running"
        case .offline: "runner offline"
        }
    }
}

/// The fleet's virtual machines and the jobs that run on them or wait for them.
public struct FleetSnapshot: Hashable, Sendable {
    public let vms: [FleetVM]
    public let jobs: [FleetJob]
    /// True when GitHub listed at least one fleet runner, so a booted VM without one is still starting.
    /// An empty list says nothing: the runners may belong to a scope the token cannot read.
    public let hasRunnerList: Bool
    public let fetchedAt: Date
    /// Forecasts keyed by job id, from `FleetForecast`. Empty without duration history.
    public private(set) var estimates: [Int: JobEstimate]

    public init(
        vms: [FleetVM],
        jobs: [FleetJob],
        hasRunnerList: Bool = false,
        fetchedAt: Date = .now,
        durations: JobDurations = .empty
    ) {
        self.vms = vms
        self.jobs = jobs
        self.hasRunnerList = hasRunnerList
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

    /// What the lane does: a watched job wins, then GitHub's busy flag and status, then Tart's state.
    public func state(of vm: FleetVM) -> LaneState {
        if let job = job(on: vm) { return .running(job) }
        if vm.isBusy { return .busy }
        if vm.isOnline == true { return .idle }
        if vm.isLocal {
            guard vm.isRunning else { return .stopped }
            return hasRunnerList ? .starting : .idle
        }
        return .offline
    }

    /// Lanes with a job on them, watched or not.
    public var busyCount: Int { vms.count { state(of: $0).isBusy } }

    /// True when a local VM is stopped or a runner is offline.
    public var hasDownLane: Bool { vms.contains { state(of: $0).isDown } }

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
    /// The sample fleet with its first local VM stopped and its jobs in line: a fleet at half size.
    public static var sampleHalfDown: FleetSnapshot {
        let sample = FleetSnapshot.sample
        let vms = sample.vms.map { vm in
            vm.name == "macos-runner-1" ? FleetVM(name: vm.name, isRunning: false) : vm
        }
        let jobs = sample.jobs.filter { $0.runnerName != "macos-runner-1" }
        return FleetSnapshot(vms: vms, jobs: jobs, hasRunnerList: true, fetchedAt: sample.fetchedAt)
    }

    /// The sample fleet as a spare host shows it: this Mac's VMs are left out, and the
    /// runner on the other host and the backlog stay.
    public static var sampleSpare: FleetSnapshot {
        let sample = FleetSnapshot.sample
        let vms = sample.vms.filter { !$0.isLocal }
        let names = Set(vms.map(\.name))
        let jobs = sample.jobs.filter { $0.runnerName.map(names.contains) ?? true }
        return FleetSnapshot(vms: vms, jobs: jobs, hasRunnerList: true, fetchedAt: sample.fetchedAt)
    }

    /// A sample fleet: two local VMs and a runner on another host, all busy, with a short backlog.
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
        let local = [
            FleetVM(name: "macos-runner-1", isRunning: true), FleetVM(name: "macos-runner-2", isRunning: true),
        ]
        let runners = [
            FleetRunner(
                id: 1, name: "macos-runner-1", isOnline: true, isBusy: true, labels: [], scope: "organization example"),
            FleetRunner(
                id: 2, name: "macos-runner-2", isOnline: true, isBusy: true, labels: [], scope: "organization example"),
            FleetRunner(
                id: 3, name: "mini-runner-1", isOnline: true, isBusy: true, labels: [], scope: "organization example"),
        ]
        return FleetSnapshot(
            vms: FleetVM.merge(local: local, runners: runners),
            jobs: jobs,
            hasRunnerList: true,
            durations: durations
        )
    }()
}
