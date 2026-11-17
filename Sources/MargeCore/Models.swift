import Foundation

/// Identifies one pull request on GitHub.
public struct PullRequestID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let owner: String
    public let repository: String
    public let number: Int

    public init(owner: String, repository: String, number: Int) {
        self.owner = owner
        self.repository = repository
        self.number = number
    }

    /// `owner/repository`.
    public var repositoryName: String { "\(owner)/\(repository)" }

    public var description: String { "\(repositoryName)#\(number)" }
}

/// Verdict of the GitHub Copilot code review on a pull request.
///
/// Copilot submits a `COMMENTED` review whose body starts with a heading such as
/// `### 🟢 Approval recommended`. The color cases mirror that emoji.
public enum CopilotReviewState: String, Sendable, Codable, CaseIterable {
    /// Copilot is not a requested reviewer and has not reviewed.
    case none
    /// Copilot is a requested reviewer and has not started.
    case requested
    /// Copilot started reviewing. Source: the `copilot_work_started` timeline event.
    case inProgress
    /// `🔴` heading. Copilot found problems it considers blocking.
    case red
    /// `🟡 Changes recommended`.
    case yellow
    /// `🔵 Needs a closer look`.
    case blue
    /// `🟢 Approval recommended`.
    case green

    /// True for the four verdict colors.
    public var isVerdict: Bool {
        switch self {
        case .red, .yellow, .blue, .green: true
        case .none, .requested, .inProgress: false
        }
    }
}

/// Copilot's review state plus details from its latest overview.
public struct CopilotStatus: Hashable, Sendable, Codable {
    public let state: CopilotReviewState
    /// Count of open findings in the latest overview. Nil when unknown.
    public let findings: Int?
    /// True when Copilot's latest review is for a commit that is no longer the head.
    public let isStale: Bool
    public let reviewedAt: Date?
    /// Copilot's comment threads from the latest verdict that are not resolved yet.
    public let unresolvedThreads: Int

    public init(
        state: CopilotReviewState,
        findings: Int? = nil,
        isStale: Bool = false,
        reviewedAt: Date? = nil,
        unresolvedThreads: Int = 0
    ) {
        self.state = state
        self.findings = findings
        self.isStale = isStale
        self.reviewedAt = reviewedAt
        self.unresolvedThreads = unresolvedThreads
    }

    public static let none = CopilotStatus(state: .none)
}

/// Aggregate review decision, as GitHub reports it in `reviewDecision`.
public enum ReviewDecision: String, Sendable, Codable, CaseIterable {
    /// The repository does not require reviews and nobody has reviewed.
    case none
    case reviewRequired
    case changesRequested
    case approved
}

/// Latest review state from one human or team reviewer.
public enum ReviewerState: String, Sendable, Codable, CaseIterable {
    case requested
    case commented
    case changesRequested
    case approved
    case dismissed
}

/// One reviewer and the state of that reviewer's latest review.
public struct ReviewerStatus: Hashable, Sendable, Codable {
    public let login: String
    public let state: ReviewerState
    /// True when the review is for a commit that is no longer the head.
    public let isStale: Bool

    public init(login: String, state: ReviewerState, isStale: Bool = false) {
        self.login = login
        self.state = state
        self.isStale = isStale
    }
}

/// Combined state of every check on the head commit.
public enum CIState: String, Sendable, Codable, CaseIterable {
    /// No checks are configured or reported.
    case none
    /// At least one check is queued and none is running.
    case queued
    /// At least one check is running.
    case inProgress
    /// At least one check failed, errored, timed out, or was cancelled.
    case failed
    /// Every check completed with success, neutral, or skipped.
    case passed
}

/// Counts of checks on the head commit.
public struct CheckSummary: Hashable, Sendable, Codable {
    public let state: CIState
    public let total: Int
    public let passed: Int
    public let failed: Int
    public let pending: Int
    /// Count of failed checks that branch protection requires.
    public let requiredFailed: Int
    /// True when branch protection marks at least one check as required.
    public let hasRequired: Bool
    /// Names of the failed checks, for tooltips.
    public let failedNames: [String]

    public init(
        state: CIState,
        total: Int = 0,
        passed: Int = 0,
        failed: Int = 0,
        pending: Int = 0,
        requiredFailed: Int = 0,
        hasRequired: Bool = false,
        failedNames: [String] = []
    ) {
        self.state = state
        self.total = total
        self.passed = passed
        self.failed = failed
        self.pending = pending
        self.requiredFailed = requiredFailed
        self.hasRequired = hasRequired
        self.failedNames = failedNames
    }

    public static let none = CheckSummary(state: .none)

    /// True when a failure should stop the self-review flow.
    ///
    /// When branch protection marks checks as required, only a required failure
    /// blocks. When nothing is required, any failure blocks.
    public var blocksMerge: Bool {
        guard state == .failed else { return false }
        return hasRequired ? requiredFailed > 0 : failed > 0
    }
}

/// GitHub's `mergeable` field.
public enum Mergeability: String, Sendable, Codable, CaseIterable {
    case unknown
    case conflicting
    case mergeable
}

/// GitHub's `mergeStateStatus` field.
public enum MergeState: String, Sendable, Codable, CaseIterable {
    case unknown
    case behind
    case blocked
    case clean
    case dirty
    case draft
    case hasHooks
    case unstable
}

/// GitHub's state for a pull request in a merge queue.
public enum MergeQueueState: String, Sendable, Codable, CaseIterable {
    case queued
    case awaitingChecks
    case mergeable
    case unmergeable
    case locked
    case unknown
}

/// A pull request's place in its repository's merge queue.
public struct MergeQueueEntry: Hashable, Sendable, Codable {
    /// 1-based position from the front of the queue.
    public let position: Int
    public let state: MergeQueueState

    public init(position: Int, state: MergeQueueState) {
        self.position = position
        self.state = state
    }
}

/// The one merge-status indicator a row shows. The cases exclude each other.
public enum MergeIndicator: Hashable, Sendable {
    /// In the merge queue. GitHub merges it when it reaches the front and checks pass.
    case queued(MergeQueueEntry)
    /// Auto-merge is on. GitHub merges it when its requirements pass.
    case autoMerge
    /// A draft.
    case draft
    /// Open for review, with no merge scheduled.
    case ready
}

/// How a stack was created.
public enum StackKind: String, Sendable, Codable, CaseIterable {
    /// Created with GitHub's stacked pull request tooling (`gh stack`) or Graphite.
    case official
    /// Inferred from base branches that point at another open pull request.
    case unofficial
}

/// Position of a pull request inside a stack.
public struct StackInfo: Hashable, Sendable, Codable {
    public let kind: StackKind
    /// 1-based position counted from the bottom of the stack.
    public let position: Int
    /// Number of pull requests in the stack.
    public let size: Int
    /// The pull request this one is based on, if any.
    public let parent: PullRequestID?
    /// Pull requests that are based on this one.
    public let children: [PullRequestID]
    /// Every pull request in the stack, including this one, sorted by number.
    public let members: [PullRequestID]

    public init(
        kind: StackKind,
        position: Int,
        size: Int,
        parent: PullRequestID?,
        children: [PullRequestID],
        members: [PullRequestID] = []
    ) {
        self.kind = kind
        self.position = position
        self.size = size
        self.parent = parent
        self.children = children
        self.members = members
    }
}

/// A snapshot of one open pull request and every status Marge tracks.
public struct PullRequest: Identifiable, Hashable, Sendable, Codable {
    public let id: PullRequestID
    public let title: String
    public let url: URL
    public let author: String
    public let isDraft: Bool
    public let baseRef: String
    public let headRef: String
    public let headSHA: String
    public let updatedAt: Date
    public let copilot: CopilotStatus
    public let reviewDecision: ReviewDecision
    public let reviewers: [ReviewerStatus]
    public let checks: CheckSummary
    public let autoMergeEnabled: Bool
    /// Set while the pull request sits in a merge queue.
    public let mergeQueue: MergeQueueEntry?
    public let mergeability: Mergeability
    public let mergeState: MergeState
    /// Count of unresolved, non-outdated review threads from any reviewer.
    public let unresolvedThreads: Int
    /// True when a commit author email carries the agent marker (for example `+claude`).
    public let isAgentAuthored: Bool
    /// True when the source found an official stack marker on this pull request.
    public let hasOfficialStackMarker: Bool
    /// Tickets and issues named in the title, with links.
    public let issues: [IssueReference]
    /// Lines added and deleted. Nil when the source did not report them.
    public let diffStat: DiffStat?
    /// Set by `StackDetector`. Nil when the pull request is not in a stack.
    public var stack: StackInfo?

    public init(
        id: PullRequestID,
        title: String,
        url: URL,
        author: String,
        isDraft: Bool = false,
        baseRef: String = "main",
        headRef: String,
        headSHA: String,
        updatedAt: Date = .now,
        copilot: CopilotStatus = .none,
        reviewDecision: ReviewDecision = .none,
        reviewers: [ReviewerStatus] = [],
        checks: CheckSummary = .none,
        autoMergeEnabled: Bool = false,
        mergeQueue: MergeQueueEntry? = nil,
        mergeability: Mergeability = .unknown,
        mergeState: MergeState = .unknown,
        unresolvedThreads: Int = 0,
        isAgentAuthored: Bool = false,
        hasOfficialStackMarker: Bool = false,
        issues: [IssueReference] = [],
        diffStat: DiffStat? = nil,
        stack: StackInfo? = nil
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.author = author
        self.isDraft = isDraft
        self.baseRef = baseRef
        self.headRef = headRef
        self.headSHA = headSHA
        self.updatedAt = updatedAt
        self.copilot = copilot
        self.reviewDecision = reviewDecision
        self.reviewers = reviewers
        self.checks = checks
        self.autoMergeEnabled = autoMergeEnabled
        self.mergeQueue = mergeQueue
        self.mergeability = mergeability
        self.mergeState = mergeState
        self.unresolvedThreads = unresolvedThreads
        self.isAgentAuthored = isAgentAuthored
        self.hasOfficialStackMarker = hasOfficialStackMarker
        self.issues = issues
        self.diffStat = diffStat
        self.stack = stack
    }

    /// The merge-status indicator for the row: queue, then auto-merge, then draft, then ready.
    public var mergeIndicator: MergeIndicator {
        if let mergeQueue { return .queued(mergeQueue) }
        if autoMergeEnabled { return .autoMerge }
        return isDraft ? .draft : .ready
    }
}

/// GitHub API rate limit as of the last request.
public struct RateLimit: Hashable, Sendable, Codable {
    public let cost: Int
    public let remaining: Int
    public let limit: Int
    public let resetAt: Date

    public init(cost: Int, remaining: Int, limit: Int, resetAt: Date) {
        self.cost = cost
        self.remaining = remaining
        self.limit = limit
        self.resetAt = resetAt
    }
}

/// The result of one refresh.
public struct Snapshot: Hashable, Sendable {
    public let pullRequests: [PullRequest]
    /// The merge queues of the pull requests' repositories, with everyone's entries.
    public let mergeQueues: [RepositoryMergeQueue]
    public let fetchedAt: Date
    public let rateLimit: RateLimit?

    public init(
        pullRequests: [PullRequest],
        mergeQueues: [RepositoryMergeQueue] = [],
        fetchedAt: Date = .now,
        rateLimit: RateLimit? = nil
    ) {
        self.pullRequests = pullRequests
        self.mergeQueues = mergeQueues
        self.fetchedAt = fetchedAt
        self.rateLimit = rateLimit
    }
}
