import Foundation

/// Fetches the owner's open pull requests from GitHub in tiers.
///
/// 1. **List**: one search query with scalar fields. About one point per refresh.
/// 2. **Detail**: reviews, threads, checks, and commit authors, only for pull requests
///    whose list fingerprint changed or whose cached detail is older than `detailMaxAge`.
/// 3. **Timeline**: the REST timeline, only while Copilot is a requested reviewer, to
///    tell "requested" from "in progress". Conditional requests make repeats free.
public actor GitHubPullRequestSource: PullRequestSource {
    public struct Configuration: Sendable, Hashable {
        public var searchQuery: String
        public var agentEmailMarker: String
        public var linearWorkspace: String?
        public var pageSize: Int
        public var maxPages: Int
        public var detailBatchSize: Int
        public var detailMaxAge: TimeInterval

        public init(
            searchQuery: String = "is:pr is:open author:@me archived:false",
            agentEmailMarker: String = "+claude",
            linearWorkspace: String? = nil,
            pageSize: Int = 100,
            maxPages: Int = 3,
            detailBatchSize: Int = 10,
            detailMaxAge: TimeInterval = 300
        ) {
            self.searchQuery = searchQuery
            self.agentEmailMarker = agentEmailMarker
            self.linearWorkspace = linearWorkspace
            self.pageSize = pageSize
            self.maxPages = maxPages
            self.detailBatchSize = detailBatchSize
            self.detailMaxAge = detailMaxAge
        }
    }

    private struct CachedDetail {
        let fingerprint: String
        let node: GraphQL.DetailNode
        let fetchedAt: Date
    }

    private let api: GitHubAPI
    private let configuration: Configuration
    private var details: [PullRequestID: CachedDetail] = [:]

    public init(api: GitHubAPI, configuration: Configuration = Configuration()) {
        self.api = api
        self.configuration = configuration
    }

    public func fetchSnapshot() async throws -> Snapshot {
        let listNodes = try await fetchList()
        let listByID = Dictionary(uniqueKeysWithValues: listNodes.compactMap { node in node.prID.map { ($0, node) } })

        let now = Date()
        let needDetail = listByID.filter { id, node in
            guard let cached = details[id] else { return true }
            return cached.fingerprint != node.fingerprint
                || now.timeIntervalSince(cached.fetchedAt) > configuration.detailMaxAge
        }
        .map(\.key)
        .sorted { ($0.repositoryName, $0.number) < ($1.repositoryName, $1.number) }

        for batch in needDetail.chunked(into: configuration.detailBatchSize) {
            let reply = try await api.graphQL(GraphQL.detailQuery(for: batch), as: GraphQL.DetailReply.self)
            for node in reply.pullRequests {
                let match = batch.first { $0.number == node.number && listByID[$0]?.id == node.id }
                guard let id = match else { continue }
                details[id] = CachedDetail(fingerprint: listByID[id]?.fingerprint ?? "", node: node, fetchedAt: now)
            }
        }
        details = details.filter { listByID[$0.key] != nil }

        var pullRequests: [PullRequest] = []
        let options = PullRequestAssembler.Options(
            agentEmailMarker: configuration.agentEmailMarker,
            linearWorkspace: configuration.linearWorkspace
        )
        for (id, node) in listByID {
            let detail = details[id]?.node
            var timeline: [TimelineEvent]?
            let copilotRequested =
                detail?.reviewRequests.nodes.contains { Copilot.isCopilot($0.requestedReviewer?.login) } ?? false
            if copilotRequested {
                timeline = try? await fetchTimeline(id)
            }
            if let pr = PullRequestAssembler.assemble(list: node, detail: detail, timeline: timeline, options: options)
            {
                pullRequests.append(pr)
            }
        }

        let repositories = Set(pullRequests.map(\.id.repositoryName)).sorted()
        return Snapshot(
            pullRequests: StackDetector.annotate(pullRequests),
            mergeQueues: await fetchQueues(for: repositories),
            fetchedAt: now,
            rateLimit: await api.lastRateLimit
        )
    }

    /// The merge queues of the repositories, one point in all. A failure hides the queues.
    private func fetchQueues(for repositories: [String]) async -> [RepositoryMergeQueue] {
        guard !repositories.isEmpty else { return [] }
        let reply = try? await api.graphQL(GraphQL.queuesQuery(for: repositories), as: GraphQL.QueuesReply.self)
        return reply?.queues ?? []
    }

    /// Asks GitHub whether each pull request merged or closed. One point per batch.
    public func outcomes(for ids: [PullRequestID]) async throws -> [PullRequestID: PullRequestClosure] {
        var result: [PullRequestID: PullRequestClosure] = [:]
        for batch in ids.chunked(into: configuration.detailBatchSize) {
            let reply = try await api.graphQL(GraphQL.outcomeQuery(for: batch), as: GraphQL.OutcomeReply.self)
            let viewer = reply.viewer?.login
            for (index, id) in batch.enumerated() {
                guard let state = reply.states["pr\(index)"] else { continue }
                let outcome: PullRequestOutcome = state.merged ? .merged : state.state == "CLOSED" ? .closed : .open
                let byViewer = viewer != nil && state.actorLogin == viewer
                result[id] = PullRequestClosure(outcome: outcome, byViewer: byViewer)
            }
        }
        return result
    }

    private func fetchList() async throws -> [GraphQL.ListNode] {
        var nodes: [GraphQL.ListNode] = []
        var after: JSONValue = .null
        for _ in 0..<configuration.maxPages {
            let reply = try await api.graphQL(
                GraphQL.listQuery,
                variables: [
                    "query": .string(configuration.searchQuery),
                    "first": .int(configuration.pageSize),
                    "after": after,
                ],
                as: GraphQL.ListReply.self
            )
            nodes.append(contentsOf: reply.search.nodes)
            guard reply.search.pageInfo.hasNextPage, let cursor = reply.search.pageInfo.endCursor else { break }
            after = .string(cursor)
        }
        return nodes
    }

    private func fetchTimeline(_ id: PullRequestID) async throws -> [TimelineEvent] {
        try await api.rest(
            path: "/repos/\(id.owner)/\(id.repository)/issues/\(id.number)/timeline",
            query: [URLQueryItem(name: "per_page", value: "100")],
            as: [TimelineEvent].self
        )
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
