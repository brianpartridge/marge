import Foundation
import Testing

@testable import MargeCore

private func pr(
    _ number: Int,
    repository: String = "r",
    base: String = "main",
    head: String,
    official: Bool = false
) -> PullRequest {
    PullRequest(
        id: PullRequestID(owner: "o", repository: repository, number: number),
        title: "PR \(number)",
        url: URL(string: "https://github.com/o/\(repository)/pull/\(number)")!,
        author: "me",
        baseRef: base,
        headRef: head,
        headSHA: "sha-\(number)",
        hasOfficialStackMarker: official
    )
}

@Suite("StackDetector")
struct StackDetectorTests {
    @Test func standalonePullRequestHasNoStack() {
        let result = StackDetector.annotate([pr(1, head: "a")])
        #expect(result[0].stack == nil)
    }

    @Test func linearStackGetsPositions() {
        let result = StackDetector.annotate([
            pr(1, head: "a"),
            pr(2, base: "a", head: "b"),
            pr(3, base: "b", head: "c"),
        ])
        #expect(result.map { $0.stack?.position } == [1, 2, 3])
        #expect(result.map { $0.stack?.size } == [3, 3, 3])
        #expect(result[0].stack?.parent == nil)
        #expect(result[1].stack?.parent?.number == 1)
        #expect(result[0].stack?.children.map(\.number) == [2])
        #expect(result.allSatisfy { $0.stack?.kind == .unofficial })
    }

    @Test func officialMarkerOnAnyMemberMarksWholeStack() {
        let result = StackDetector.annotate([
            pr(1, head: "a"),
            pr(2, base: "a", head: "b", official: true),
        ])
        #expect(result.allSatisfy { $0.stack?.kind == .official })
    }

    @Test func branchesInOtherRepositoriesDoNotLink() {
        let result = StackDetector.annotate([
            pr(1, repository: "r1", head: "a"),
            pr(2, repository: "r2", base: "a", head: "b"),
        ])
        #expect(result.allSatisfy { $0.stack == nil })
    }

    @Test func forkedStackCountsEveryMember() {
        let result = StackDetector.annotate([
            pr(1, head: "a"),
            pr(2, base: "a", head: "b"),
            pr(3, base: "a", head: "c"),
        ])
        #expect(result[0].stack?.children.map(\.number) == [2, 3])
        #expect(result.map { $0.stack?.size } == [3, 3, 3])
        #expect(result.map { $0.stack?.position } == [1, 2, 2])
    }

    @Test func membersListTheWholeStack() {
        let result = StackDetector.annotate([
            pr(3, base: "b", head: "c"),
            pr(1, head: "a"),
            pr(2, base: "a", head: "b"),
        ])
        #expect(result.allSatisfy { $0.stack?.members.map(\.number) == [1, 2, 3] })
    }

    @Test func readinessCountsReadyNonDraftMembers() {
        let prs = StackDetector.annotate([
            pr(1, head: "a"),
            pr(2, base: "a", head: "b"),
            pr(3, base: "b", head: "c"),
            pr(9, head: "solo"),
        ])
        let phases: [Int: Phase] = [1: .needsSelfReview, 2: .readyToMerge, 3: .working]
        let readiness = StackDetector.readiness(of: prs[0], in: prs) { phases[$0.id.number] ?? .draft }
        #expect(readiness == StackReadiness(ready: 2, total: 3))
        #expect(readiness?.isComplete == false)
        #expect(StackDetector.readiness(of: prs[3], in: prs) { _ in .needsSelfReview } == nil)
    }

    @Test func readinessIsCompleteWhenEveryMemberIsReady() {
        let prs = StackDetector.annotate([pr(1, head: "a"), pr(2, base: "a", head: "b")])
        let complete = StackDetector.readiness(of: prs[1], in: prs) { _ in .merging }
        #expect(complete?.isComplete == true)
    }

    @Test func draftMembersAreNotReady() {
        var draft = pr(2, base: "a", head: "b")
        draft = PullRequest(
            id: draft.id, title: draft.title, url: draft.url, author: draft.author, isDraft: true,
            baseRef: draft.baseRef, headRef: draft.headRef, headSHA: draft.headSHA
        )
        let prs = StackDetector.annotate([pr(1, head: "a"), draft])
        let readiness = StackDetector.readiness(of: prs[0], in: prs) { _ in .needsSelfReview }
        #expect(readiness == StackReadiness(ready: 1, total: 2))
    }

    @Test func lowestUnreadyAncestorMutesEverythingAbove() {
        let prs = StackDetector.annotate([
            pr(1, head: "a"),
            pr(2, base: "a", head: "b"),
            pr(3, base: "b", head: "c"),
            pr(4, base: "c", head: "d"),
        ])
        // 1 ready, 2 not ready, 3 ready, 4 not ready.
        let phases: [Int: Phase] = [1: .needsSelfReview, 2: .working, 3: .readyToMerge, 4: .blocked]
        let phase: (PullRequest) -> Phase = { phases[$0.id.number] ?? .draft }
        #expect(StackDetector.lowestUnreadyAncestor(of: prs[0], in: prs, phase: phase) == nil)
        #expect(StackDetector.lowestUnreadyAncestor(of: prs[1], in: prs, phase: phase) == nil)
        #expect(StackDetector.lowestUnreadyAncestor(of: prs[2], in: prs, phase: phase)?.number == 2)
        #expect(StackDetector.lowestUnreadyAncestor(of: prs[3], in: prs, phase: phase)?.number == 2)
    }

    @Test func draftAncestorMutes() {
        var draft = pr(1, head: "a")
        draft = PullRequest(
            id: draft.id, title: draft.title, url: draft.url, author: draft.author, isDraft: true,
            baseRef: draft.baseRef, headRef: draft.headRef, headSHA: draft.headSHA
        )
        let prs = StackDetector.annotate([draft, pr(2, base: "a", head: "b")])
        let lowest = StackDetector.lowestUnreadyAncestor(of: prs[1], in: prs) { _ in .needsSelfReview }
        #expect(lowest?.number == 1)
    }

    @Test func standaloneIsNeverMuted() {
        let prs = [pr(9, head: "solo")]
        #expect(StackDetector.lowestUnreadyAncestor(of: prs[0], in: prs) { _ in .blocked } == nil)
    }

    @Test func cyclesTerminate() {
        let result = StackDetector.annotate([
            pr(1, base: "b", head: "a"),
            pr(2, base: "a", head: "b"),
        ])
        #expect(result.allSatisfy { $0.stack != nil })
        #expect(result.map { $0.stack?.size } == [2, 2])
    }
}
