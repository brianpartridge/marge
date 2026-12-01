import Foundation

/// The runner lists: the organization's, or each repository's when GitHub refuses it.
extension GitHubActionsFleet {
    public struct RunnersReply: Decodable, Sendable {
        public struct Runner: Decodable, Sendable {
            public struct Label: Decodable, Sendable {
                public let name: String
            }

            public let id: Int
            public let name: String
            public let status: String
            public let busy: Bool
            public let labels: [Label]
        }

        public let runners: [Runner]
    }

    /// The runners GitHub listed, where they came from, and why a list is missing.
    public struct RunnersReport: Sendable {
        public var runners: [FleetRunner] = []
        /// The scopes that served a list.
        public var scopes: [String] = []
        /// Owners without any list, with GitHub's reason.
        public var refusals: [String] = []
        /// False when a list that could hold fleet runners was not read: an owner without any
        /// list, or one repository list refused while another served. `refusals` can miss the second.
        public var isComplete = true

        public init() {}

        /// True when GitHub served at least one runner list.
        public var hasList: Bool { !scopes.isEmpty }

        /// One line for the status text, or nil when nothing was asked.
        public var note: String? {
            var parts: [String] = []
            if hasList, !runners.isEmpty || refusals.isEmpty {
                parts.append("GitHub lists \(runners.count) fleet runners for \(scopes.joined(separator: ", "))")
            }
            parts.append(contentsOf: refusals)
            return parts.isEmpty ? nil : parts.joined(separator: ". ")
        }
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
            public let workflowId: Int?

            enum CodingKeys: String, CodingKey {
                case id, name, event
                case headBranch = "head_branch"
                case pullRequests = "pull_requests"
                case workflowId = "workflow_id"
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
            public let conclusion: String?
            public let runnerName: String?
            public let createdAt: Date?
            public let startedAt: Date?
            public let completedAt: Date?
            public let htmlUrl: URL

            enum CodingKeys: String, CodingKey {
                case id, name, status, labels, conclusion
                case runnerName = "runner_name"
                case createdAt = "created_at"
                case startedAt = "started_at"
                case completedAt = "completed_at"
                case htmlUrl = "html_url"
            }
        }

        public let jobs: [Job]
    }

    /// The fleet's runners as GitHub lists them, for the owners of the repositories.
    ///
    /// The organization list covers every runner at once. It needs a token that may
    /// read the organization's self-hosted runners: a fine-grained runners token with
    /// that read permission, or a `gh` token with `admin:org` from an org admin. When
    /// GitHub refuses it, each repository's list is read instead, which needs admin
    /// rights on the repository.
    public func runners(in repositories: [String]) async -> RunnersReport {
        var report = RunnersReport()
        var seen: Set<Int> = []
        // A personal account has no organization list (404). Its refusal is noise once another
        // owner's list served runners, so it is kept apart and dropped in that case.
        var userAccountRefusals: [String] = []
        let byOwner = Dictionary(grouping: repositories) { String($0.prefix { $0 != "/" }) }
        for (owner, repos) in byOwner.sorted(by: { $0.key < $1.key }) {
            let organization = "organization \(owner)"
            var reasons: [String] = []
            var organizationStatus: Int?
            switch await runnerList(path: "orgs/\(owner)/actions/runners", scope: organization) {
            case .list(let runners):
                report.scopes.append(organization)
                report.runners.append(contentsOf: runners.filter { seen.insert($0.id).inserted })
                continue
            case .refused(let reason, let status):
                reasons.append(reason)
                organizationStatus = status
            }
            var served = false
            var found = 0
            for repository in repos.sorted() {
                let scope = "repository \(repository)"
                switch await runnerList(path: "repos/\(repository)/actions/runners", scope: scope) {
                case .list(let runners):
                    served = true
                    report.scopes.append(scope)
                    let new = runners.filter { seen.insert($0.id).inserted }
                    found += new.count
                    report.runners.append(contentsOf: new)
                case .refused(let reason, _):
                    reasons.append(reason)
                    report.isComplete = false
                }
            }
            if !served {
                report.isComplete = false
                let refusal = "No runner list for \(owner): " + reasons.joined(separator: "; ")
                if organizationStatus == 404 {
                    userAccountRefusals.append(refusal)
                } else {
                    report.refusals.append(refusal)
                }
            } else if found == 0, organizationStatus == 403 {
                // A user account has no organization list, which is fine. A refused one with
                // empty repository lists means the runners belong to the organization.
                report.refusals.append(reasons[0])
            }
        }
        if report.runners.isEmpty {
            report.refusals.append(contentsOf: userAccountRefusals)
        }
        return report
    }

    enum RunnerListResult {
        case list([FleetRunner])
        /// GitHub's reason, and the HTTP status for a 403 or 404.
        case refused(String, status: Int?)
    }

    /// One runner list. An HTTP refusal is remembered for `accessRetryInterval`; other errors are not.
    private func runnerList(path: String, scope: String) async -> RunnerListResult {
        if let refused = refusedScopes[scope] {
            if Date.now.timeIntervalSince(refused.at) < Self.accessRetryInterval {
                return .refused(refused.reason, status: refused.status)
            }
            refusedScopes[scope] = nil
        }
        do {
            let reply = try await (runnersAPI ?? api).rest(
                path: path, query: [URLQueryItem(name: "per_page", value: "100")], as: RunnersReply.self)
            return .list(reply.runners.compactMap { Self.fleetRunner($0, scope: scope, label: label) })
        } catch GitHubError.http(let status, let body) {
            let reason = Self.refusalReason(
                scope: scope, status: status, body: body, usesRunnersToken: runnersAPI != nil)
            refusedScopes[scope] = Refusal(at: .now, reason: reason, status: status)
            return .refused(reason, status: status)
        } catch {
            return .refused("\(scope): \(error.localizedDescription)", status: nil)
        }
    }

    /// GitHub's message for a refused list, with a hint on the token for an organization.
    static func refusalReason(scope: String, status: Int, body: String, usesRunnersToken: Bool) -> String {
        struct Message: Decodable {
            let message: String
        }
        let message = (try? JSONDecoder().decode(Message.self, from: Data(body.utf8)))?.message ?? "HTTP \(status)"
        var reason = "\(scope): \(message)"
        if status == 401, usesRunnersToken {
            reason += " (the runners token is not valid)"
        } else if status == 403, scope.hasPrefix("organization ") {
            reason +=
                usesRunnersToken
                ? " (the runners token needs read access to the organization's self-hosted runners)"
                : " (set a runners token in Settings, or add the admin:org scope to gh as an org admin)"
        }
        return reason
    }

    /// A fleet runner from a REST runner, or nil when it lacks the fleet label.
    static func fleetRunner(_ runner: RunnersReply.Runner, scope: String, label: String) -> FleetRunner? {
        let labels = runner.labels.map(\.name)
        guard labels.contains(label) else { return nil }
        return FleetRunner(
            id: runner.id, name: runner.name, isOnline: runner.status == "online", isBusy: runner.busy,
            labels: labels, scope: scope)
    }
}
