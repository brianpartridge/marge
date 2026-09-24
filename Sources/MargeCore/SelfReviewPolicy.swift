import Foundation

/// Rules that decide when a pull request is ready for the owner's own review.
///
/// The goal: do not look at an agent-authored pull request until every other
/// check has passed. Each gate is configurable.
public struct SelfReviewPolicy: Hashable, Sendable, Codable {
    /// Wait for a completed Copilot review before self-review.
    public var requireCopilot: Bool
    /// Copilot verdicts that pass the Copilot gate.
    public var copilotPassingVerdicts: Set<CopilotReviewState>
    /// Wait for an approving `reviewDecision` before self-review.
    public var requireApproval: Bool
    /// Wait until every review thread is resolved before self-review.
    public var requireResolvedThreads: Bool
    /// Include draft pull requests in the self-review flow.
    public var includeDrafts: Bool
    /// Only agent-authored pull requests enter the self-review flow.
    public var agentOnly: Bool

    public init(
        requireCopilot: Bool = true,
        copilotPassingVerdicts: Set<CopilotReviewState> = [.green, .blue],
        requireApproval: Bool = false,
        requireResolvedThreads: Bool = true,
        includeDrafts: Bool = false,
        agentOnly: Bool = true
    ) {
        self.requireCopilot = requireCopilot
        self.copilotPassingVerdicts = copilotPassingVerdicts
        self.requireApproval = requireApproval
        self.requireResolvedThreads = requireResolvedThreads
        self.includeDrafts = includeDrafts
        self.agentOnly = agentOnly
    }

    public static let `default` = SelfReviewPolicy()
}
