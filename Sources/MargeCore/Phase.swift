import Foundation

/// Where a pull request sits in its lifecycle, from Marge's point of view.
///
/// The order matters. Later cases need the owner's attention more than earlier ones.
public enum Phase: Int, Sendable, Codable, CaseIterable, Comparable {
    /// Draft. Nothing to do until it is marked ready.
    case draft
    /// Checks or Copilot are still pending.
    case working
    /// Every gate passes, and a requested reviewer has not approved yet.
    case waitingForReview
    /// Auto-merge is on and every gate passes. GitHub will merge it.
    case merging
    /// Every gate passes and the owner has reviewed the head commit.
    case readyToMerge
    /// A check failed, changes were requested, threads are unresolved, or the branch conflicts.
    case blocked
    /// Every gate passes and the owner has not reviewed the head commit.
    case needsSelfReview

    public static func < (lhs: Phase, rhs: Phase) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Computes the phase for one pull request.
    ///
    /// - Parameters:
    ///   - pr: The pull request snapshot.
    ///   - policy: The self-review gates.
    ///   - reviewedHeads: Head commit SHAs the owner has already reviewed.
    public static func of(
        _ pr: PullRequest,
        policy: SelfReviewPolicy = .default,
        reviewedHeads: Set<String> = []
    ) -> Phase {
        if pr.isDraft, !policy.includeDrafts {
            return .draft
        }

        // A queued pull request is GitHub's to merge. Its checks run in the queue, so
        // the usual gates do not apply. One the queue cannot merge needs attention.
        if let queue = pr.mergeQueue {
            return queue.state == .unmergeable ? .blocked : .merging
        }

        let hasHardBlocker =
            pr.checks.blocksMerge
            || pr.reviewDecision == .changesRequested
            || pr.mergeability == .conflicting
        if hasHardBlocker {
            return .blocked
        }

        if pr.checks.state == .queued || pr.checks.state == .inProgress {
            return .working
        }

        if policy.requireCopilot, let copilotPhase = copilotGate(pr.copilot) {
            return copilotPhase
        }

        if policy.requireResolvedThreads, pr.unresolvedThreads > 0 {
            return .blocked
        }

        if isWaitingForReviewers(pr) {
            return .waitingForReview
        }

        let selfReviewApplies = !policy.agentOnly || pr.isAgentAuthored
        if selfReviewApplies, !reviewedHeads.contains(pr.headSHA) {
            return .needsSelfReview
        }

        return pr.autoMergeEnabled ? .merging : .readyToMerge
    }

    /// True when a reviewer is involved and has not approved.
    ///
    /// Branch protection that still requires a review counts. So does any open
    /// review request. With reviewers but no approval at all, the pull request waits.
    /// With no reviewers, nothing is pending.
    static func isWaitingForReviewers(_ pr: PullRequest) -> Bool {
        if pr.reviewDecision == .reviewRequired {
            return true
        }
        guard !pr.reviewers.isEmpty else { return false }
        if pr.reviewers.contains(where: { $0.state == .requested }) {
            return true
        }
        return !pr.reviewers.contains { $0.state == .approved }
    }

    /// Nil when the Copilot gate passes. Otherwise the phase that describes the wait.
    /// Any verdict, whatever its color, passes once every comment from that verdict is
    /// resolved. Open comments block. A running or requested review waits.
    private static func copilotGate(_ copilot: CopilotStatus) -> Phase? {
        switch copilot.state {
        case .none:
            // Copilot is not part of this repository's flow. Nothing to wait for.
            return nil
        case .requested, .inProgress:
            return .working
        case .red, .yellow, .blue, .green:
            return copilot.unresolvedThreads == 0 ? nil : .blocked
        }
    }
}

/// The group a pull request is listed under. Sections appear in this order.
public enum ListSection: Int, Sendable, Codable, CaseIterable, Comparable {
    /// In the merge queue, or auto-merge is on. GitHub merges it when its gates pass.
    case merging
    /// Every gate passes and any reviewer has approved. The owner acts next.
    case readyForYou
    /// Every gate passes. A reviewer has not approved yet.
    case waitingForOthers
    /// Copilot, CI, or the agent are still iterating. Drafts sit here too.
    case wip

    public static func < (lhs: ListSection, rhs: ListSection) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The section the phase alone implies. Stack readiness and notifications use this.
    public init(phase: Phase) {
        switch phase {
        case .needsSelfReview, .readyToMerge, .merging: self = .readyForYou
        case .waitingForReview: self = .waitingForOthers
        case .draft, .working, .blocked: self = .wip
        }
    }

    /// The section a row is listed under. Merge intent wins over the phase: a pull
    /// request in the merge queue or with auto-merge on sits at the top whatever its
    /// phase, because GitHub merges it as soon as its gates pass.
    public static func of(_ pr: PullRequest, phase: Phase) -> ListSection {
        if pr.mergeQueue != nil || pr.autoMergeEnabled {
            return .merging
        }
        return ListSection(phase: phase)
    }

    public var title: String {
        switch self {
        case .merging: "Merging"
        case .readyForYou: "Ready for you"
        case .waitingForOthers: "Waiting for others"
        case .wip: "WIP"
        }
    }
}
