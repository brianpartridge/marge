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
            official: Bool = false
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
                mergeability: mergeability,
                unresolvedThreads: unresolvedThreads,
                isAgentAuthored: agent,
                hasOfficialStackMarker: official
            )
        }

        return [
            make(
                101, "Add retry to network layer",
                headRef: "feature/retry",
                copilot: .green,
                reviewDecision: .approved,
                reviewers: [ReviewerStatus(login: "alice", state: .approved)],
                checks: CheckSummary(state: .passed, total: 4, passed: 4)
            ),
            make(
                102, "Refactor settings storage",
                headRef: "feature/settings",
                copilot: .inProgress,
                reviewDecision: .reviewRequired,
                reviewers: [ReviewerStatus(login: "bob", state: .requested)],
                checks: CheckSummary(state: .inProgress, total: 4, passed: 2, pending: 2)
            ),
            make(
                103, "Fix crash on launch",
                headRef: "fix/launch-crash",
                copilot: .red,
                reviewDecision: .changesRequested,
                reviewers: [ReviewerStatus(login: "alice", state: .changesRequested)],
                checks: CheckSummary(state: .failed, total: 4, passed: 3, failed: 1),
                unresolvedThreads: 2
            ),
            make(
                104, "WIP: new onboarding",
                isDraft: true,
                headRef: "feature/onboarding",
                checks: CheckSummary(state: .queued, total: 4, pending: 4)
            ),
            make(
                105, "Stack 1/3: extract model",
                headRef: "stack/model",
                copilot: .blue,
                reviewDecision: .approved,
                checks: CheckSummary(state: .passed, total: 4, passed: 4),
                autoMerge: true,
                official: true
            ),
            make(
                106, "Stack 2/3: add view",
                baseRef: "stack/model",
                headRef: "stack/view",
                copilot: .yellow,
                checks: CheckSummary(state: .passed, total: 4, passed: 4)
            ),
            make(
                107, "Stack 3/3: wire it up",
                baseRef: "stack/view",
                headRef: "stack/wiring",
                copilot: .requested,
                checks: CheckSummary(state: .queued, total: 4, pending: 4)
            ),
        ]
    }()
}
