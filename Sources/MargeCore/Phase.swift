import Foundation

/// Where a pull request sits in its lifecycle, from Marge's point of view.
///
/// The order matters. Later cases need the owner's attention more than earlier ones.
public enum Phase: Int, Sendable, Codable, CaseIterable, Comparable {
    /// Draft. Nothing to do until it is marked ready.
    case draft
    /// Checks, Copilot, or requested reviews are still pending.
    case working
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

        let hasHardBlocker =
            pr.checks.blocksMerge
            || pr.reviewDecision == .changesRequested
            || pr.mergeability == .conflicting
            || pr.copilot.state == .red
        if hasHardBlocker {
            return .blocked
        }

        if pr.checks.state == .queued || pr.checks.state == .inProgress {
            return .working
        }

        if policy.requireCopilot, let copilotPhase = copilotGate(pr.copilot, policy: policy) {
            return copilotPhase
        }

        if policy.requireResolvedThreads, pr.unresolvedThreads > 0 {
            return .blocked
        }

        if policy.requireApproval, pr.reviewDecision != .approved {
            return .working
        }

        let selfReviewApplies = !policy.agentOnly || pr.isAgentAuthored
        if selfReviewApplies, !reviewedHeads.contains(pr.headSHA) {
            return .needsSelfReview
        }

        return pr.autoMergeEnabled ? .merging : .readyToMerge
    }

    /// Nil when the Copilot gate passes. Otherwise the phase that describes the wait.
    private static func copilotGate(_ copilot: CopilotStatus, policy: SelfReviewPolicy) -> Phase? {
        switch copilot.state {
        case .none:
            // Copilot is not part of this repository's flow. Nothing to wait for.
            return nil
        case .requested, .inProgress:
            return .working
        case .red, .yellow, .blue, .green:
            if copilot.isStale {
                return .working
            }
            return policy.copilotPassingVerdicts.contains(copilot.state) ? nil : .blocked
        }
    }
}
