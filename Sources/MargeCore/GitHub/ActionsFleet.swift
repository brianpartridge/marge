import Foundation

/// Reads the self-hosted fleet's workload from the GitHub Actions REST API.
///
/// The runners API needs org admin, so Marge reads the jobs instead: every queued
/// or running workflow run in the watched repositories, then each run's jobs, kept
/// to the ones whose labels include the fleet label. A job's `runner_name` says
/// which VM runs it. Every GET is conditional, so unchanged replies cost nothing.
public actor GitHubActionsFleet {
    public let label: String
    private let api: GitHubAPI
    /// The REST budget seen on the last poll.
    public private(set) var lastRateLimit: RateLimit?

    public init(api: GitHubAPI, label: String = "tartelet") {
        self.api = api
        self.label = label
    }

    public struct RunsReply: Decodable, Sendable {
        public struct Run: Decodable, Sendable {
            public struct PullRequestRef: Decodable, Sendable {
                public let number: Int
            }

            public let id: Int
            public let name: String?
            public let event: String
            public let headBranch: String?
            public let pullRequests: [PullRequestRef]?

            enum CodingKeys: String, CodingKey {
                case id, name, event
                case headBranch = "head_branch"
                case pullRequests = "pull_requests"
            }
        }

        public let workflowRuns: [Run]

        enum CodingKeys: String, CodingKey {
            case workflowRuns = "workflow_runs"
        }
    }

    public struct JobsReply: Decodable, Sendable {
        public struct Job: Decodable, Sendable {
            public let id: Int
            public let name: String
            public let status: String
            public let labels: [String]
            public let runnerName: String?
            public let createdAt: Date?
            public let startedAt: Date?
            public let htmlUrl: URL

            enum CodingKeys: String, CodingKey {
                case id, name, status, labels
                case runnerName = "runner_name"
                case createdAt = "created_at"
                case startedAt = "started_at"
                case htmlUrl = "html_url"
            }
        }

        public let jobs: [Job]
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
                    result.append(
                        contentsOf: reply.jobs.compactMap { Self.fleetJob($0, run: run, in: repository, label: label) })
                }
            }
        }
        lastRateLimit = await api.lastRESTRateLimit
        // A run can be listed as queued and in progress between two calls. Keep one copy of each job.
        var seen: Set<Int> = []
        return result.filter { seen.insert($0.id).inserted }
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
