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

    @Test func cyclesTerminate() {
        let result = StackDetector.annotate([
            pr(1, base: "b", head: "a"),
            pr(2, base: "a", head: "b"),
        ])
        #expect(result.allSatisfy { $0.stack != nil })
        #expect(result.map { $0.stack?.size } == [2, 2])
    }
}
