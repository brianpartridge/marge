import Foundation
import Testing

@testable import MargeCore

private func pr(
    number: Int = 1,
    isDraft: Bool = false,
    copilot: CopilotStatus = CopilotStatus(state: .green),
    reviewDecision: ReviewDecision = .none,
    reviewers: [ReviewerStatus] = [],
    checks: CheckSummary = CheckSummary(state: .passed, total: 1, passed: 1),
    autoMerge: Bool = false,
    queue: MergeQueueEntry? = nil,
    mergeability: Mergeability = .mergeable,
    unresolvedThreads: Int = 0,
    agent: Bool = true
) -> PullRequest {
    PullRequest(
        id: PullRequestID(owner: "o", repository: "r", number: number),
        title: "PR \(number)",
        url: URL(string: "https://github.com/o/r/pull/\(number)")!,
        author: "me",
        isDraft: isDraft,
        headRef: "branch-\(number)",
        headSHA: "sha-\(number)",
        copilot: copilot,
        reviewDecision: reviewDecision,
        reviewers: reviewers,
        checks: checks,
        autoMergeEnabled: autoMerge,
        mergeQueue: queue,
        mergeability: mergeability,
        unresolvedThreads: unresolvedThreads,
        isAgentAuthored: agent
    )
}

private func failed(required: Bool, hasRequired: Bool) -> CheckSummary {
    CheckSummary(
        state: .failed,
        total: 2,
        passed: 1,
        failed: 1,
        requiredFailed: required ? 1 : 0,
        hasRequired: hasRequired,
        failedNames: ["lint"]
    )
}

@Suite("Phase")
struct PhaseTests {
    @Test func draftsAreDraft() {
        #expect(Phase.of(pr(isDraft: true)) == .draft)
    }

    @Test func draftsCanBeIncluded() {
        let policy = SelfReviewPolicy(includeDrafts: true)
        #expect(Phase.of(pr(isDraft: true), policy: policy) == .needsSelfReview)
    }

    @Test func requiredCheckFailureBlocks() {
        #expect(Phase.of(pr(checks: failed(required: true, hasRequired: true))) == .blocked)
    }

    @Test func optionalCheckFailureDoesNotBlock() {
        #expect(Phase.of(pr(checks: failed(required: false, hasRequired: true))) == .needsSelfReview)
    }

    @Test func anyFailureBlocksWhenNothingIsRequired() {
        #expect(Phase.of(pr(checks: failed(required: false, hasRequired: false))) == .blocked)
    }

    @Test func changesRequestedBlocks() {
        #expect(Phase.of(pr(reviewDecision: .changesRequested)) == .blocked)
    }

    @Test func conflictsBlock() {
        #expect(Phase.of(pr(mergeability: .conflicting)) == .blocked)
    }

    @Test(arguments: [CopilotReviewState.red, .yellow, .blue, .green])
    func anyVerdictPassesOnceItsCommentsAreResolved(verdict: CopilotReviewState) {
        #expect(Phase.of(pr(copilot: CopilotStatus(state: verdict, unresolvedThreads: 0))) == .needsSelfReview)
    }

    @Test(arguments: [CopilotReviewState.red, .yellow, .blue, .green])
    func openCopilotCommentsBlock(verdict: CopilotReviewState) {
        #expect(Phase.of(pr(copilot: CopilotStatus(state: verdict, unresolvedThreads: 2))) == .blocked)
    }

    @Test func staleVerdictWithResolvedCommentsPasses() {
        #expect(Phase.of(pr(copilot: CopilotStatus(state: .yellow, isStale: true))) == .needsSelfReview)
    }

    @Test func copilotGateCanBeTurnedOff() {
        let relaxed = SelfReviewPolicy(requireCopilot: false)
        #expect(
            Phase.of(pr(copilot: CopilotStatus(state: .red, unresolvedThreads: 3)), policy: relaxed) == .needsSelfReview
        )
    }

    @Test func copilotNotRequestedPasses() {
        #expect(Phase.of(pr(copilot: .none)) == .needsSelfReview)
    }

    @Test func unresolvedThreadsBlock() {
        #expect(Phase.of(pr(unresolvedThreads: 1)) == .blocked)
        let relaxed = SelfReviewPolicy(requireResolvedThreads: false)
        #expect(Phase.of(pr(unresolvedThreads: 1), policy: relaxed) == .needsSelfReview)
    }

    @Test(arguments: [CIState.queued, .inProgress])
    func pendingChecksAreWorking(state: CIState) {
        #expect(Phase.of(pr(checks: CheckSummary(state: state, total: 1, pending: 1))) == .working)
    }

    @Test(arguments: [CopilotReviewState.requested, .inProgress])
    func pendingCopilotIsWorking(state: CopilotReviewState) {
        #expect(Phase.of(pr(copilot: CopilotStatus(state: state))) == .working)
        let relaxed = SelfReviewPolicy(requireCopilot: false)
        #expect(Phase.of(pr(copilot: CopilotStatus(state: state)), policy: relaxed) == .needsSelfReview)
    }

    @Test func requiredReviewWaits() {
        #expect(Phase.of(pr(reviewDecision: .reviewRequired)) == .waitingForReview)
        #expect(Phase.of(pr(reviewDecision: .approved)) == .needsSelfReview)
    }

    @Test func openReviewRequestWaits() {
        let requested = [
            ReviewerStatus(login: "alice", state: .approved), ReviewerStatus(login: "bob", state: .requested),
        ]
        #expect(Phase.of(pr(reviewers: requested)) == .waitingForReview)
    }

    @Test func reviewersWithoutApprovalWait() {
        let commented = [ReviewerStatus(login: "alice", state: .commented)]
        #expect(Phase.of(pr(reviewers: commented)) == .waitingForReview)
    }

    @Test func approvedReviewerIsReady() {
        let approved = [
            ReviewerStatus(login: "alice", state: .approved), ReviewerStatus(login: "bob", state: .commented),
        ]
        #expect(Phase.of(pr(reviewers: approved)) == .needsSelfReview)
    }

    @Test func noReviewersIsReady() {
        #expect(Phase.of(pr()) == .needsSelfReview)
    }

    @Test func blockersOutrankWaiting() {
        let requested = [ReviewerStatus(login: "bob", state: .requested)]
        #expect(Phase.of(pr(reviewDecision: .changesRequested, reviewers: requested)) == .blocked)
        #expect(Phase.of(pr(copilot: CopilotStatus(state: .requested), reviewers: requested)) == .working)
    }

    @Test func reviewedHeadIsReadyToMerge() {
        #expect(Phase.of(pr(), reviewedHeads: ["sha-1"]) == .readyToMerge)
    }

    @Test func reviewedHeadWithAutoMergeIsMerging() {
        #expect(Phase.of(pr(autoMerge: true), reviewedHeads: ["sha-1"]) == .merging)
    }

    @Test func newHeadNeedsReviewAgain() {
        #expect(Phase.of(pr(), reviewedHeads: ["old-sha"]) == .needsSelfReview)
    }

    @Test func humanAuthoredSkipsSelfReviewWhenAgentOnly() {
        #expect(Phase.of(pr(agent: false)) == .readyToMerge)
        let everyone = SelfReviewPolicy(agentOnly: false)
        #expect(Phase.of(pr(agent: false), policy: everyone) == .needsSelfReview)
    }

    @Test func queuedPullRequestIsMerging() {
        let entry = MergeQueueEntry(position: 2, state: .awaitingChecks)
        // Checks still run in the queue, and nobody marked it reviewed. The queue owns it.
        let queued = pr(checks: CheckSummary(state: .inProgress, total: 1, pending: 1), queue: entry)
        #expect(Phase.of(queued) == .merging)
        #expect(ListSection(phase: Phase.of(queued)) == .readyForYou)
    }

    @Test func unmergeableQueueEntryBlocks() {
        let entry = MergeQueueEntry(position: 1, state: .unmergeable)
        #expect(Phase.of(pr(queue: entry)) == .blocked)
    }

    @Test func mergeIndicatorPicksOneState() {
        let entry = MergeQueueEntry(position: 1, state: .queued)
        #expect(pr(autoMerge: true, queue: entry).mergeIndicator == .queued(entry))
        #expect(pr(autoMerge: true).mergeIndicator == .autoMerge)
        #expect(pr(isDraft: true).mergeIndicator == .draft)
        #expect(pr().mergeIndicator == .ready)
    }

    @Test func needsSelfReviewOutranksBlocked() {
        #expect(Phase.needsSelfReview > Phase.blocked)
        #expect(Phase.blocked > Phase.working)
        #expect(Phase.waitingForReview > Phase.working)
        #expect(Phase.working > Phase.draft)
    }
}

@Suite("ListSection")
struct SectionTests {
    @Test func phasesMapToSections() {
        #expect(ListSection(phase: .needsSelfReview) == .readyForYou)
        #expect(ListSection(phase: .readyToMerge) == .readyForYou)
        #expect(ListSection(phase: .merging) == .readyForYou)
        #expect(ListSection(phase: .waitingForReview) == .waitingForOthers)
        #expect(ListSection(phase: .blocked) == .wip)
        #expect(ListSection(phase: .working) == .wip)
        #expect(ListSection(phase: .draft) == .wip)
    }

    @Test func sectionsOrderMergingFirst() {
        #expect(ListSection.allCases == [.merging, .readyForYou, .waitingForOthers, .wip])
    }

    @Test func queuedAndAutoMergeRowsListUnderMerging() {
        let entry = MergeQueueEntry(position: 1, state: .queued)
        let queued = pr(queue: entry)
        #expect(ListSection.of(queued, phase: Phase.of(queued)) == .merging)
        let autoMerge = pr(autoMerge: true)
        #expect(ListSection.of(autoMerge, phase: Phase.of(autoMerge)) == .merging)
    }

    @Test func autoMergeOutranksThePhase() {
        // GitHub still merges it once the checks pass, so it belongs at the top even while blocked.
        let failing = pr(checks: CheckSummary(state: .failed, total: 1, failed: 1), autoMerge: true)
        #expect(Phase.of(failing) == .blocked)
        #expect(ListSection.of(failing, phase: .blocked) == .merging)
        #expect(ListSection(phase: .blocked) == .wip)
    }

    @Test func otherRowsListByPhase() {
        let plain = pr()
        #expect(ListSection.of(plain, phase: .needsSelfReview) == .readyForYou)
        #expect(ListSection.of(plain, phase: .waitingForReview) == .waitingForOthers)
        #expect(ListSection.of(plain, phase: .working) == .wip)
    }
}

@Suite("Rollup")
struct RollupTests {
    @Test func emptyRollupHasNoHeadline() {
        let rollup = Rollup(phases: [])
        #expect(rollup.total == 0)
        #expect(rollup.headline == nil)
        #expect(rollup.badge == nil)
    }

    @Test func headlineIsMostUrgentPhase() {
        let rollup = Rollup(phases: [.draft, .working, .blocked, .working])
        #expect(rollup.headline == .blocked)
        #expect(rollup.count(.working) == 2)
    }

    @Test func badgeCountsWorkForOwner() {
        let rollup = Rollup(phases: [.needsSelfReview, .blocked, .working, .readyToMerge])
        #expect(rollup.needsOwner == 2)
        #expect(rollup.badge == "2")
    }

    @Test func sectionCountsFollowTheListedSection() {
        let rollup = Rollup(rows: [(.blocked, .merging), (.merging, .merging), (.working, .wip)])
        #expect(rollup.count(ListSection.merging) == 2)
        #expect(rollup.count(ListSection.wip) == 1)
        #expect(rollup.count(ListSection.readyForYou) == 0)
        #expect(rollup.count(Phase.blocked) == 1)
    }

    /// One pull request that merges, two ready for the owner, and three in work.
    private let mixed = Rollup(rows: [
        (.merging, .merging),
        (.needsSelfReview, .readyForYou), (.readyToMerge, .readyForYou),
        (.working, .wip), (.blocked, .wip), (.draft, .wip),
    ])

    @Test func menuBarCountsShowEachNonEmptySectionInOrder() {
        #expect(
            mixed.menuBarCounts() == [
                SectionCount(section: .merging, count: 1),
                SectionCount(section: .readyForYou, count: 2),
                SectionCount(section: .wip, count: 3),
            ])
    }

    @Test func menuBarCountsLeaveOutHiddenSections() {
        let counts = mixed.menuBarCounts(hiding: [.merging, .waitingForOthers, .wip])
        #expect(counts == [SectionCount(section: .readyForYou, count: 2)])
    }

    @Test func menuBarCountsAreEmptyWhenEachShownSectionIsEmpty() {
        #expect(mixed.menuBarCounts(hiding: [.merging, .readyForYou, .wip]).isEmpty)
        #expect(mixed.menuBarCounts(hiding: Set(ListSection.allCases)).isEmpty)
        #expect(Rollup(phases: []).menuBarCounts().isEmpty)
    }
}
