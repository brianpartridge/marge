import Foundation

/// Turns decoded GitHub replies into a `PullRequest`.
public enum PullRequestAssembler {
    public struct Options: Sendable, Hashable {
        /// The login of the token owner. Excluded from the reviewer list.
        public var viewerLogin: String?
        /// Substring in a commit author email that marks agent-authored commits.
        public var agentEmailMarker: String
        /// Linear workspace for ticket links when the body gives none.
        public var linearWorkspace: String?

        public init(viewerLogin: String? = nil, agentEmailMarker: String = "+claude", linearWorkspace: String? = nil) {
            self.viewerLogin = viewerLogin
            self.agentEmailMarker = agentEmailMarker
            self.linearWorkspace = linearWorkspace
        }
    }

    public static func assemble(
        list: GraphQL.ListNode,
        detail: GraphQL.DetailNode?,
        timeline: [TimelineEvent]?,
        options: Options = Options()
    ) -> PullRequest? {
        guard let id = list.prID else { return nil }
        let head = list.headRefOid

        let copilot = copilotStatus(detail: detail, timeline: timeline, head: head)
        let checks = checkSummary(detail: detail, rollupState: list.commits.rollupState)
        let reviewers = reviewerStatuses(detail: detail, head: head, author: list.author?.login, options: options)
        let unresolved = detail?.reviewThreads.nodes.filter { !$0.isResolved && !$0.isOutdated }.count ?? 0
        let isAgent =
            detail?.authors.nodes.contains { node in
                guard let email = node.commit.author?.email, !options.agentEmailMarker.isEmpty else { return false }
                return email.localizedCaseInsensitiveContains(options.agentEmailMarker)
            } ?? false

        return PullRequest(
            id: id,
            title: list.title,
            url: list.url,
            author: list.author?.login ?? "ghost",
            isDraft: list.isDraft,
            baseRef: list.baseRefName,
            headRef: list.headRefName,
            headSHA: head,
            updatedAt: list.updatedAt,
            copilot: copilot,
            reviewDecision: reviewDecision(list.reviewDecision),
            reviewers: reviewers,
            checks: checks,
            autoMergeEnabled: list.autoMergeRequest != nil,
            mergeQueue: list.mergeQueueEntry.map {
                MergeQueueEntry(position: $0.position, state: mergeQueueState($0.state))
            },
            mergeability: mergeability(list.mergeable),
            mergeState: mergeState(list.mergeStateStatus),
            unresolvedThreads: unresolved,
            isAgentAuthored: isAgent,
            hasOfficialStackMarker: StackMarkers.isOfficial(body: detail?.body),
            issues: IssueReferences.find(
                inTitle: list.title,
                body: detail?.body,
                repository: id.repositoryName,
                linearWorkspace: options.linearWorkspace
            ),
            diffStat: list.diffStat
        )
    }

    // MARK: - Copilot

    static func copilotStatus(detail: GraphQL.DetailNode?, timeline: [TimelineEvent]?, head: String) -> CopilotStatus {
        guard let detail else { return .none }
        let requested = detail.reviewRequests.nodes.contains { Copilot.isCopilot($0.requestedReviewer?.login) }
        let latest =
            detail.reviews.nodes
            .filter { Copilot.isCopilot($0.author?.login) }
            .max { ($0.submittedAt ?? .distantPast) < ($1.submittedAt ?? .distantPast) }

        if requested {
            let started = Copilot.hasStartedWork(after: latest?.submittedAt, events: timeline ?? [])
            return CopilotStatus(state: started ? .inProgress : .requested, reviewedAt: latest?.submittedAt)
        }
        guard let latest else { return .none }
        let overview = CopilotOverview.parse(latest.body)
        let verdict = overview?.verdict ?? .blue
        let isStale = latest.commit.map { $0.oid != head } ?? false
        return CopilotStatus(
            state: verdict,
            findings: overview?.findings,
            isStale: isStale,
            reviewedAt: latest.submittedAt,
            unresolvedThreads: openCopilotThreads(in: detail, verdict: latest)
        )
    }

    /// Copilot threads from the given review that are not resolved. Outdated threads
    /// count until someone resolves them. Without review ids, every open Copilot
    /// thread counts.
    static func openCopilotThreads(in detail: GraphQL.DetailNode, verdict: GraphQL.DetailNode.Review) -> Int {
        detail.reviewThreads.nodes.count { thread in
            guard !thread.isResolved, let first = thread.comments.nodes.first else { return false }
            guard Copilot.isCopilot(first.author?.login) else { return false }
            guard let reviewID = verdict.id, let threadReview = first.pullRequestReview?.id else { return true }
            return threadReview == reviewID
        }
    }

    // MARK: - Checks

    static func checkSummary(detail: GraphQL.DetailNode?, rollupState: String?) -> CheckSummary {
        guard let rollup = detail?.commits.nodes.first?.commit.statusCheckRollup else {
            return CheckSummary(state: coarseState(rollupState))
        }
        var passed = 0
        var failed = 0
        var pending = 0
        var running = 0
        var requiredFailed = 0
        var hasRequired = false
        var failedNames: [String] = []

        let contexts = latestRuns(rollup.contexts.nodes)
        for context in contexts {
            let required = context.isRequired ?? false
            hasRequired = hasRequired || required
            switch classify(context) {
            case .passed:
                passed += 1
            case .failed:
                failed += 1
                failedNames.append(context.displayName)
                if required { requiredFailed += 1 }
            case .running:
                running += 1
            case .queued:
                pending += 1
            }
        }

        let total = contexts.count
        return CheckSummary(
            state: combinedState(total: total, failed: failed, running: running, pending: pending),
            total: total,
            passed: passed,
            failed: failed,
            pending: pending + running,
            requiredFailed: requiredFailed,
            hasRequired: hasRequired,
            failedNames: failedNames
        )
    }

    private static func combinedState(total: Int, failed: Int, running: Int, pending: Int) -> CIState {
        if total == 0 { return .none }
        if failed > 0 { return .failed }
        if running > 0 { return .inProgress }
        if pending > 0 { return .queued }
        return .passed
    }

    private enum ContextOutcome {
        case passed, failed, running, queued
    }

    private static func classify(_ context: GraphQL.DetailNode.Context) -> ContextOutcome {
        if context.typename == "StatusContext" {
            switch context.state {
            case "SUCCESS": return .passed
            case "ERROR", "FAILURE": return .failed
            case "PENDING": return .queued
            default: return .queued
            }
        }
        switch context.status {
        case "COMPLETED":
            switch context.conclusion {
            case "SUCCESS", "NEUTRAL", "SKIPPED": return .passed
            default: return .failed
            }
        case "IN_PROGRESS":
            return .running
        default:
            return .queued
        }
    }

    /// Maps the list-tier `statusCheckRollup.state` when no detail is available.
    static func coarseState(_ state: String?) -> CIState {
        switch state {
        case "SUCCESS": .passed
        case "FAILURE", "ERROR": .failed
        case "PENDING", "EXPECTED": .inProgress
        default: .none
        }
    }

    // MARK: - Reviewers

    static func reviewerStatuses(
        detail: GraphQL.DetailNode?,
        head: String,
        author: String?,
        options: Options
    ) -> [ReviewerStatus] {
        guard let detail else { return [] }
        var result: [ReviewerStatus] = []
        var seen: Set<String> = []

        for review in detail.latestReviews.nodes {
            guard let login = review.author?.login, !Copilot.isCopilot(login) else { continue }
            if login == author || login == options.viewerLogin { continue }
            guard let state = reviewerState(review.state) else { continue }
            let stale = review.commit.map { $0.oid != head } ?? false
            result.append(ReviewerStatus(login: login, state: state, isStale: stale))
            seen.insert(login)
        }
        for request in detail.reviewRequests.nodes {
            let login = request.requestedReviewer?.login ?? request.requestedReviewer?.slug
            guard let login, !Copilot.isCopilot(login), !seen.contains(login) else { continue }
            result.append(ReviewerStatus(login: login, state: .requested))
            seen.insert(login)
        }
        return result.sorted { $0.login < $1.login }
    }

    private static func reviewerState(_ raw: String) -> ReviewerState? {
        switch raw {
        case "APPROVED": .approved
        case "CHANGES_REQUESTED": .changesRequested
        case "COMMENTED": .commented
        case "DISMISSED": .dismissed
        case "PENDING": nil
        default: nil
        }
    }

    // MARK: - Enums

    static func reviewDecision(_ raw: String?) -> ReviewDecision {
        switch raw {
        case "APPROVED": .approved
        case "CHANGES_REQUESTED": .changesRequested
        case "REVIEW_REQUIRED": .reviewRequired
        default: .none
        }
    }

    static func mergeQueueState(_ raw: String) -> MergeQueueState {
        switch raw {
        case "QUEUED": .queued
        case "AWAITING_CHECKS": .awaitingChecks
        case "MERGEABLE": .mergeable
        case "UNMERGEABLE": .unmergeable
        case "LOCKED": .locked
        default: .unknown
        }
    }

    static func mergeability(_ raw: String) -> Mergeability {
        switch raw {
        case "MERGEABLE": .mergeable
        case "CONFLICTING": .conflicting
        default: .unknown
        }
    }

    static func mergeState(_ raw: String) -> MergeState {
        switch raw {
        case "BEHIND": .behind
        case "BLOCKED": .blocked
        case "CLEAN": .clean
        case "DIRTY": .dirty
        case "DRAFT": .draft
        case "HAS_HOOKS": .hasHooks
        case "UNSTABLE": .unstable
        default: .unknown
        }
    }
}
