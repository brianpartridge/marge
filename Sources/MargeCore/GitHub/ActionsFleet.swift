import Foundation

/// Reads the self-hosted fleet's workload and runners from the GitHub Actions REST API.
///
/// Jobs: every queued or running workflow run in the watched repositories, then each
/// run's jobs, kept to the ones whose labels include the fleet label. A job's
/// `runner_name` says which runner runs it. Runners: the organization's list when the
/// token may read it, else each repository's list, through `runnersAPI` when a
/// read-only runners token is set. A refused list is retried after
/// `accessRetryInterval`. Every GET is conditional, so unchanged replies cost nothing.
public actor GitHubActionsFleet {
    public let label: String
    let api: GitHubAPI
    /// A client with a token that may read the runner lists, else nil to use `api`.
    let runnersAPI: GitHubAPI?
    /// The REST budget seen on the last poll.
    public private(set) var lastRateLimit: RateLimit?
    /// Run times of recent completed fleet jobs, for the forecast.
    public private(set) var durations = JobDurations()
    /// Workflows seen with fleet jobs, per repository. Only their history is read.
    private var workflowIDs: [String: Set<Int>] = [:]
    private var historyReadAt: Date?
    /// How often the completed runs are read again.
    public static let historyInterval: TimeInterval = 20 * 60
    /// Completed runs read per workflow.
    public static let historyRuns = 10

    /// A refused runner list: GitHub's reason, the HTTP status, and when.
    struct Refusal {
        let at: Date
        let reason: String
        let status: Int
    }

    /// Scopes whose runner list GitHub refused.
    var refusedScopes: [String: Refusal] = [:]
    /// How long a refused runner list waits before Marge asks again.
    public static let accessRetryInterval: TimeInterval = 15 * 60

    public init(api: GitHubAPI, runnersAPI: GitHubAPI? = nil, label: String = "tartelet") {
        self.api = api
        self.runnersAPI = runnersAPI
        self.label = label
    }

    /// The fleet's queued and running jobs across the repositories, newest run first.
    public func jobs(in repositories: [String]) async throws -> [FleetJob] {
        var result: [FleetJob] = []
        for repository in repositories {
            for status in ["queued", "in_progress"] {
                let runs = try await api.rest(
                    path: "repos/\(repository)/actions/runs",
                    query: [URLQueryItem(name: "status", value: status), URLQueryItem(name: "per_page", value: "50")],
                    as: RunsReply.self
                )
                for run in runs.workflowRuns {
                    let reply = try await api.rest(
                        path: "repos/\(repository)/actions/runs/\(run.id)/jobs",
                        query: [URLQueryItem(name: "per_page", value: "100")],
                        as: JobsReply.self
                    )
                    let jobs = reply.jobs.compactMap { Self.fleetJob($0, run: run, in: repository, label: label) }
                    if !jobs.isEmpty, let workflowID = run.workflowId {
                        workflowIDs[repository, default: []].insert(workflowID)
                    }
                    result.append(contentsOf: jobs)
                }
            }
        }
        await readHistoryIfDue()
        lastRateLimit = await api.lastRESTRateLimit
        // A run can be listed as queued and in progress between two calls. Keep one copy of each job.
        var seen: Set<Int> = []
        return result.filter { seen.insert($0.id).inserted }
    }

    /// Reads the recent completed runs of the workflows seen so far, every `historyInterval`.
    private func readHistoryIfDue() async {
        if let historyReadAt, Date.now.timeIntervalSince(historyReadAt) < Self.historyInterval {
            return
        }
        guard !workflowIDs.isEmpty else { return }
        historyReadAt = .now
        for (repository, ids) in workflowIDs {
            for workflowID in ids.sorted() {
                let runs = try? await api.rest(
                    path: "repos/\(repository)/actions/workflows/\(workflowID)/runs",
                    query: [
                        URLQueryItem(name: "status", value: "completed"),
                        URLQueryItem(name: "per_page", value: String(Self.historyRuns)),
                    ],
                    as: RunsReply.self
                )
                for run in runs?.workflowRuns ?? [] {
                    let reply = try? await api.rest(
                        path: "repos/\(repository)/actions/runs/\(run.id)/jobs",
                        query: [URLQueryItem(name: "per_page", value: "100")],
                        as: JobsReply.self
                    )
                    for job in reply?.jobs ?? [] {
                        guard let duration = Self.duration(of: job, label: label) else { continue }
                        durations.record(
                            repository: repository, workflow: run.name ?? "Workflow", job: job.name, duration: duration)
                    }
                }
            }
        }
    }

    /// The run time of a successful fleet job, or nil for any other job.
    static func duration(of job: JobsReply.Job, label: String) -> TimeInterval? {
        guard job.labels.contains(label), job.conclusion == "success",
            let started = job.startedAt, let completed = job.completedAt
        else { return nil }
        let seconds = completed.timeIntervalSince(started)
        return seconds > 0 ? seconds : nil
    }

    /// A fleet job from a REST job, or nil when it targets other runners or has finished.
    static func fleetJob(_ job: JobsReply.Job, run: RunsReply.Run, in repository: String, label: String) -> FleetJob? {
        guard job.labels.contains(label) else { return nil }
        let status: FleetJobStatus
        switch job.status {
        case "queued", "waiting", "pending": status = .queued
        case "in_progress": status = .inProgress
        default: return nil
        }
        return FleetJob(
            id: job.id,
            repositoryName: repository,
            workflowName: run.name ?? "Workflow",
            name: job.name,
            event: run.event,
            headBranch: run.headBranch,
            pullRequestNumbers: run.pullRequests?.map(\.number) ?? [],
            status: status,
            runnerName: job.runnerName.flatMap { $0.isEmpty ? nil : $0 },
            since: status == .inProgress ? job.startedAt ?? job.createdAt : job.createdAt ?? job.startedAt,
            url: job.htmlUrl
        )
    }
}
