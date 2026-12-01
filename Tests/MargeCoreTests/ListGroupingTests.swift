import Foundation
import Testing

@testable import MargeCore

private func pr(
    _ repository: String,
    _ number: Int,
    isDraft: Bool = false,
    reviewDecision: ReviewDecision = .none,
    autoMerge: Bool = false
) -> PullRequest {
    PullRequest(
        id: PullRequestID(owner: "o", repository: repository, number: number),
        title: "PR \(number)",
        url: URL(string: "https://github.com/o/\(repository)/pull/\(number)")!,
        author: "me",
        isDraft: isDraft,
        headRef: "branch-\(number)",
        headSHA: "sha-\(repository)-\(number)",
        copilot: CopilotStatus(state: .green),
        reviewDecision: reviewDecision,
        reviewers: [],
        checks: CheckSummary(state: .passed, total: 1, passed: 1),
        autoMergeEnabled: autoMerge,
        mergeQueue: nil,
        mergeability: .mergeable,
        unresolvedThreads: 0,
        isAgentAuthored: true
    )
}

@Suite("ListGrouping")
struct ListGroupingTests {
    private let policy = SelfReviewPolicy()

    private func phase(_ pr: PullRequest) -> Phase {
        Phase.of(pr, policy: policy, reviewedHeads: [])
    }

    private func groups(_ grouping: ListGrouping, _ pullRequests: [PullRequest]) -> [ListGroup] {
        grouping.groups(of: pullRequests, phase: phase)
    }

    private let mixed = [
        pr("zeta", 2, isDraft: true),
        pr("Alpha", 9),
        pr("zeta", 1),
        pr("alpha", 4, isDraft: true),
        pr("zeta", 3, autoMerge: true),
        pr("Alpha", 5, isDraft: true),
    ]

    @Test func statusGroupsFollowTheSectionOrder() {
        let result = groups(.status, mixed)
        #expect(result.map(\.title) == ["Merging", "Ready for you", "WIP"])
        #expect(result.map(\.id) == [.merging, .readyForYou, .wip].map(ListGroup.id(for:)))
    }

    @Test func statusGroupsOrderRowsByRepositoryThenNumber() {
        let result = groups(.status, mixed)
        #expect(result[1].pullRequests.map(\.id.description) == ["o/Alpha#9", "o/zeta#1"])
        #expect(result[2].pullRequests.map(\.id.description) == ["o/Alpha#5", "o/alpha#4", "o/zeta#2"])
    }

    @Test func repositoryGroupsFollowTheNameWithoutRegardToCase() {
        let result = groups(.repository, mixed)
        #expect(result.map(\.title) == ["o/Alpha", "o/alpha", "o/zeta"])
        #expect(result.map(\.id) == ["o/Alpha", "o/alpha", "o/zeta"].map(ListGroup.id(forRepository:)))
    }

    @Test func repositoryGroupsOrderRowsBySectionThenNumber() {
        let result = groups(.repository, mixed)
        #expect(result[0].pullRequests.map(\.id.number) == [9, 5], "ready for you comes before WIP")
        #expect(result[2].pullRequests.map(\.id.number) == [3, 1, 2], "merging, then ready, then WIP")
    }

    @Test func aGroupIsNeverEmptyAndEveryRowIsListedOnce() {
        #expect(groups(.status, []).isEmpty)
        #expect(groups(.repository, []).isEmpty)
        for grouping in ListGrouping.allCases {
            let result = groups(grouping, mixed)
            #expect(result.allSatisfy { !$0.pullRequests.isEmpty })
            #expect(Set(result.flatMap(\.pullRequests).map(\.id)) == Set(mixed.map(\.id)))
            #expect(result.flatMap(\.pullRequests).count == mixed.count)
        }
    }

    @Test func groupIdentifiersDoNotCollide() {
        let ids =
            ListSection.allCases.map(ListGroup.id(for:))
            + [ListGroup.id(forRepository: "0"), ListGroup.mergeQueuesID, ListGroup.fleetID]
        #expect(Set(ids).count == ids.count)
    }
}
