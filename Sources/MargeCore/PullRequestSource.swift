import Foundation

/// Anything that can produce the current set of open pull requests.
public protocol PullRequestSource: Sendable {
    func fetchSnapshot() async throws -> Snapshot

    /// What happened to pull requests that left the open list, and who did it. Default: unknown.
    func outcomes(for ids: [PullRequestID]) async throws -> [PullRequestID: PullRequestClosure]
}

extension PullRequestSource {
    public func outcomes(for ids: [PullRequestID]) async throws -> [PullRequestID: PullRequestClosure] {
        [:]
    }
}

/// Returns fixed sample data. Used in previews and with `MARGE_SAMPLE=1`.
public struct SamplePullRequestSource: PullRequestSource {
    /// The API points the sample reports as left, to show a low budget.
    public let remainingBudget: Int

    public init(remainingBudget: Int = 5000) {
        self.remainingBudget = remainingBudget
    }

    public func fetchSnapshot() async throws -> Snapshot {
        Snapshot(
            pullRequests: StackDetector.annotate(PullRequest.samples),
            mergeQueues: RepositoryMergeQueue.samples,
            rateLimit: RateLimit(
                cost: 0, remaining: remainingBudget, limit: 5000, resetAt: .now.addingTimeInterval(3600))
        )
    }
}
