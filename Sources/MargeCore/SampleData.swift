import Foundation

extension PullRequest {
    /// Sample pull requests that cover every phase. Used by previews and the stub source.
    public static let samples: [PullRequest] = {
        let repo = "example/widgets"
        let owner = "example"
        let repository = "widgets"

        func make(
            _ number: Int,
            _ title: String,
            isDraft: Bool = false,
            baseRef: String = "main",
            headRef: String,
            copilot: CopilotReviewState = .none,
            agent: Bool = true,
            reviewDecision: ReviewDecision = .none,
            reviewers: [ReviewerStatus] = [],
            checks: CheckSummary = .none,
            autoMerge: Bool = false,
            mergeability: Mergeability = .mergeable,
            unresolvedThreads: Int = 0,
            official: Bool = false,
            issues: [IssueReference] = [],
            queue: MergeQueueEntry? = nil,
            diff: DiffStat? = nil
        ) -> PullRequest {
            PullRequest(
                id: PullRequestID(owner: owner, repository: repository, number: number),
                title: title,
                url: URL(string: "https://github.com/\(repo)/pull/\(number)")!,
                author: "brianpartridge",
                isDraft: isDraft,
                baseRef: baseRef,
                headRef: headRef,
                headSHA: String(format: "%040x", number),
                copilot: CopilotStatus(state: copilot),
                reviewDecision: reviewDecision,
                reviewers: reviewers,
                checks: checks,
                autoMergeEnabled: autoMerge,
                mergeQueue: queue,
                mergeability: mergeability,
                unresolvedThreads: unresolvedThreads,
                isAgentAuthored: agent,
                hasOfficialStackMarker: official,
                issues: issues,
                diffStat: diff
            )
        }

        return [
            make(
                101, "Add retry to network layer (WIDG-42)",
                headRef: "feature/retry",
                copilot: .green,
                reviewDecision: .approved,
                reviewers: [ReviewerStatus(login: "alice", state: .approved)],
                checks: CheckSummary(state: .passed, total: 4, passed: 4),
                issues: [IssueReference(key: "WIDG-42", url: URL(string: "https://linear.app/example/issue/WIDG-42")!)],
                diff: DiffStat(additions: 142, deletions: 38)
            ),
            make(
                102, "Refactor settings storage",
                headRef: "feature/settings",
                copilot: .green,
                reviewDecision: .reviewRequired,
                reviewers: [ReviewerStatus(login: "bob", state: .requested)],
                checks: CheckSummary(state: .passed, total: 4, passed: 4),
                diff: DiffStat(additions: 410, deletions: 395)
            ),
            make(
                103, "Fix crash on launch #88",
                headRef: "fix/launch-crash",
                copilot: .red,
                reviewDecision: .changesRequested,
                reviewers: [ReviewerStatus(login: "alice", state: .changesRequested)],
                checks: CheckSummary(state: .failed, total: 4, passed: 3, failed: 1),
                unresolvedThreads: 2,
                issues: [IssueReference(key: "#88", url: URL(string: "https://github.com/example/widgets/issues/88")!)],
                diff: DiffStat(additions: 3, deletions: 1)
            ),
            make(
                104, "WIP: new onboarding",
                isDraft: true,
                headRef: "feature/onboarding",
                checks: CheckSummary(state: .queued, total: 4, pending: 4),
                diff: DiffStat(additions: 1830, deletions: 12)
            ),
            make(
                105, "Stack 1/3: extract model",
                headRef: "stack/model",
                copilot: .blue,
                reviewDecision: .approved,
                checks: CheckSummary(state: .passed, total: 4, passed: 4),
                autoMerge: true,
                official: true,
                diff: DiffStat(additions: 260, deletions: 0)
            ),
            make(
                106, "Stack 2/3: add view",
                baseRef: "stack/model",
                headRef: "stack/view",
                copilot: .yellow,
                checks: CheckSummary(state: .passed, total: 4, passed: 4),
                diff: DiffStat(additions: 95, deletions: 140)
            ),
            make(
                107, "Stack 3/3: wire it up",
                baseRef: "stack/view",
                headRef: "stack/wiring",
                copilot: .requested,
                checks: CheckSummary(state: .queued, total: 4, pending: 4),
                diff: DiffStat(additions: 0, deletions: 0)
            ),
            make(
                108, "Cache 1/2: add store",
                headRef: "cache/store",
                copilot: .green,
                checks: CheckSummary(state: .passed, total: 4, passed: 4),
                diff: DiffStat(additions: 64, deletions: 8)
            ),
            make(
                109, "Cache 2/2: use store",
                baseRef: "cache/store",
                headRef: "cache/use",
                copilot: .green,
                checks: CheckSummary(state: .passed, total: 4, passed: 4),
                diff: DiffStat(additions: 12, deletions: 57)
            ),
            make(
                110, "Bump the logging library",
                headRef: "chore/logging",
                copilot: .green,
                reviewDecision: .approved,
                checks: CheckSummary(state: .inProgress, total: 4, passed: 2, pending: 2),
                queue: MergeQueueEntry(position: 2, state: .awaitingChecks),
                diff: DiffStat(additions: 2, deletions: 2)
            ),
        ]
    }()
}

extension ClaudeSessionIndex {
    /// Sessions that match the sample pull requests. Used by previews and `--snapshot`.
    public static let sample: ClaudeSessionIndex = {
        let repository = "example/widgets"
        return ClaudeSessionIndex(sessions: [
            ClaudeSession(
                id: "local_00000000-0000-0000-0000-000000000101",
                title: "Retry network requests",
                branch: "feature/retry",
                lastActivityAt: Date(timeIntervalSince1970: 1_790_300_000),
                pullRequests: [ClaudeSessionPullRequest(repository: repository, number: 101, branch: "feature/retry")]
            ),
            ClaudeSession(
                id: "local_00000000-0000-0000-0000-000000000103",
                title: "Launch crash investigation",
                branch: "fix/launch-crash",
                lastActivityAt: Date(timeIntervalSince1970: 1_790_200_000),
                pullRequests: [
                    ClaudeSessionPullRequest(repository: repository, number: 103, branch: "fix/launch-crash")
                ]
            ),
            ClaudeSession(
                id: "local_00000000-0000-0000-0000-000000000105",
                title: "Model extraction stack",
                branch: "stack/wiring",
                lastActivityAt: Date(timeIntervalSince1970: 1_790_250_000),
                pullRequests: [
                    ClaudeSessionPullRequest(repository: repository, number: 105, branch: "stack/model"),
                    ClaudeSessionPullRequest(repository: repository, number: 106, branch: "stack/view"),
                    ClaudeSessionPullRequest(repository: repository, number: 107, branch: "stack/wiring"),
                ]
            ),
            ClaudeSession(
                id: "local_00000000-0000-0000-0000-000000000199",
                title: "Older model extraction attempt",
                branch: "stack/model",
                lastActivityAt: Date(timeIntervalSince1970: 1_790_100_000),
                isArchived: true,
                pullRequests: [ClaudeSessionPullRequest(repository: repository, number: 105, branch: "stack/model")]
            ),
        ])
    }()
}
