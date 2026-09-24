import Foundation

/// Anything that can produce the current set of open pull requests.
public protocol PullRequestSource: Sendable {
    func fetchSnapshot() async throws -> Snapshot
}

/// Returns fixed sample data. Used in previews and with `MARGE_SAMPLE=1`.
public struct SamplePullRequestSource: PullRequestSource {
    public init() {}

    public func fetchSnapshot() async throws -> Snapshot {
        Snapshot(
            pullRequests: StackDetector.annotate(PullRequest.samples),
            rateLimit: RateLimit(cost: 0, remaining: 5000, limit: 5000, resetAt: .now.addingTimeInterval(3600))
        )
    }
}
