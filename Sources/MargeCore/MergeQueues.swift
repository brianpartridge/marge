import Foundation

/// One pull request waiting in a repository's merge queue, yours or anyone's.
public struct MergeQueueEntryInfo: Hashable, Sendable, Codable, Identifiable {
    public var id: Int { number }
    public let number: Int
    public let title: String
    public let author: String
    /// 1-based position from the front of the queue.
    public let position: Int
    public let state: MergeQueueState
    public let enqueuedAt: Date
    /// GitHub's estimate, in seconds, when it has one.
    public let estimatedTimeToMerge: TimeInterval?
    /// True when the viewer authored the pull request.
    public let isOwn: Bool
    public let url: URL

    public init(
        number: Int,
        title: String,
        author: String,
        position: Int,
        state: MergeQueueState,
        enqueuedAt: Date,
        estimatedTimeToMerge: TimeInterval?,
        isOwn: Bool,
        url: URL
    ) {
        self.number = number
        self.title = title
        self.author = author
        self.position = position
        self.state = state
        self.enqueuedAt = enqueuedAt
        self.estimatedTimeToMerge = estimatedTimeToMerge
        self.isOwn = isOwn
        self.url = url
    }
}

/// A repository's merge queue for one branch, with every entry in order.
public struct RepositoryMergeQueue: Hashable, Sendable, Codable, Identifiable {
    public var id: String { "\(repositoryName)/\(branch)" }
    /// `owner/repository`.
    public let repositoryName: String
    public let branch: String
    public let url: URL
    public let entries: [MergeQueueEntryInfo]

    public init(repositoryName: String, branch: String, url: URL, entries: [MergeQueueEntryInfo]) {
        self.repositoryName = repositoryName
        self.branch = branch
        self.url = url
        self.entries = entries.sorted { $0.position < $1.position }
    }

    /// Seconds until the last entry merges, from GitHub's estimates, or nil without one.
    public var estimatedDrainTime: TimeInterval? {
        entries.compactMap(\.estimatedTimeToMerge).max()
    }
}

extension RepositoryMergeQueue {
    /// A queue for the sample repository, with one of the owner's pull requests in it.
    public static let samples: [RepositoryMergeQueue] = {
        let base = URL(string: "https://github.com/example/widgets/pull/")!
        let entries = [
            MergeQueueEntryInfo(
                number: 98, title: "Tighten retry budget", author: "sam", position: 1, state: .locked,
                enqueuedAt: .now.addingTimeInterval(-900), estimatedTimeToMerge: 120, isOwn: false,
                url: base.appending(path: "98")),
            MergeQueueEntryInfo(
                number: 110, title: "Bump the logging library", author: "you", position: 2, state: .awaitingChecks,
                enqueuedAt: .now.addingTimeInterval(-420), estimatedTimeToMerge: 830, isOwn: true,
                url: base.appending(path: "110")),
            MergeQueueEntryInfo(
                number: 112, title: "Localize the onboarding copy", author: "ana", position: 3, state: .queued,
                enqueuedAt: .now.addingTimeInterval(-60), estimatedTimeToMerge: 1500, isOwn: false,
                url: base.appending(path: "112")),
        ]
        let queue = RepositoryMergeQueue(
            repositoryName: "example/widgets",
            branch: "main",
            url: URL(string: "https://github.com/example/widgets/queue/main")!,
            entries: entries
        )
        return [queue]
    }()
}
