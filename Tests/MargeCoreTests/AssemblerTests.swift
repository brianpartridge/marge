import Foundation
import Testing

@testable import MargeCore

/// Replies captured from the GitHub API on 2026-09-24, trimmed.
private enum Fixtures {
    static let list = """
        {
          "search": {
            "issueCount": 1,
            "pageInfo": {"hasNextPage": false, "endCursor": null},
            "nodes": [{
              "id": "PR_kwDO1", "number": 375,
              "title": "Document required dependency injection",
              "url": "https://github.com/onesilo/onesilo-apple/pull/375",
              "isDraft": true, "updatedAt": "2026-09-24T19:10:46Z",
              "headRefOid": "f326e77c0e283d2c66e7a6760691383fa94484b7",
              "baseRefName": "main", "headRefName": "docs/bp/required-injection-docs",
              "reviewDecision": null, "mergeable": "MERGEABLE", "mergeStateStatus": "CLEAN",
              "additions": 120, "deletions": 34,
              "author": {"login": "brianpartridge"},
              "repository": {"nameWithOwner": "onesilo/onesilo-apple"},
              "autoMergeRequest": null,
              "mergeQueueEntry": {"position": 3, "state": "AWAITING_CHECKS"},
              "commits": {"nodes": [{"commit": {"statusCheckRollup": {"state": "SUCCESS"}}}]}
            }]
          },
          "rateLimit": {"cost": 1, "remaining": 4860, "limit": 5000, "resetAt": "2026-09-24T20:02:09Z"}
        }
        """

    static let stackFooter = """
        <sub>Stack created with <a href=\\"https://github.com/github/gh-stack\\">GitHub Stacks CLI</a></sub>
        """

    static let copilotRequest = """
        {"requestedReviewer": {"__typename": "Bot", "login": "copilot-pull-request-reviewer"}}
        """

    /// Review threads: an old Copilot thread resolved, an old one open, one on the latest verdict, one human.
    static func threads(latestThreadResolved: Bool) -> String {
        """
        {"totalCount": 4, "nodes": [
                  {"isResolved": true, "isOutdated": true,
                   "comments": {"nodes": [{"author": {"login": "copilot-pull-request-reviewer"},
                                           "pullRequestReview": {"id": "R1"}}]}},
                  {"isResolved": false, "isOutdated": true,
                   "comments": {"nodes": [{"author": {"login": "copilot-pull-request-reviewer"},
                                           "pullRequestReview": {"id": "R1"}}]}},
                  {"isResolved": \(latestThreadResolved), "isOutdated": false,
                   "comments": {"nodes": [{"author": {"login": "copilot-pull-request-reviewer"},
                                           "pullRequestReview": {"id": "R2"}}]}},
                  {"isResolved": false, "isOutdated": false,
                   "comments": {"nodes": [{"author": {"login": "alice"}}]}}
                ]}
        """
    }

    static func detail(
        copilotRequested: Bool,
        body: String,
        reviewOid: String,
        latestThreadResolved: Bool = true
    ) -> String {
        let request = copilotRequested ? copilotRequest : ""
        let escapedBody = body.replacingOccurrences(of: "\n", with: "\\n")
        return """
            {
              "pr0": {"pullRequest": {
                "id": "PR_kwDO1", "number": 375,
                "headRefOid": "f326e77c0e283d2c66e7a6760691383fa94484b7",
                "body": "Some text\\n\\n\(stackFooter)",
                "reviewRequests": {"nodes": [\(request)]},
                "latestReviews": {"nodes": [
                  {"author": {"__typename": "Bot", "login": "copilot-pull-request-reviewer"}, "state": "COMMENTED",
                   "submittedAt": "2026-09-24T19:10:46Z", "commit": {"oid": "\(reviewOid)"}},
                  {"author": {"__typename": "User", "login": "alice"}, "state": "APPROVED",
                   "submittedAt": "2026-09-24T19:12:00Z", "commit": {"oid": "0f9a906db1aa7ad8413dac7aeccac3d2a883ced4"}}
                ]},
                "reviews": {"nodes": [
                  {"id": "R1", "author": {"__typename": "Bot", "login": "copilot-pull-request-reviewer"},
                   "state": "COMMENTED",
                   "submittedAt": "2026-09-24T19:03:07Z", "commit": {"oid": "0f9a906db1aa7ad8413dac7aeccac3d2a883ced4"},
                   "body": "### 🟡 Changes recommended\\n\\n**Findings:** 2"},
                  {"id": "R2", "author": {"__typename": "Bot", "login": "copilot-pull-request-reviewer"},
                   "state": "COMMENTED",
                   "submittedAt": "2026-09-24T19:10:46Z", "commit": {"oid": "\(reviewOid)"},
                   "body": "\(escapedBody)"}
                ]},
                "reviewThreads": \(threads(latestThreadResolved: latestThreadResolved)),
                "commits": {"nodes": [{"commit": {"statusCheckRollup": {"state": "SUCCESS", "contexts": {"nodes": [
                  {"__typename": "CheckRun", "name": "SwiftLint",
                   "status": "COMPLETED", "conclusion": "SUCCESS", "isRequired": false},
                  {"__typename": "CheckRun", "name": "Build (hosted)",
                   "status": "COMPLETED", "conclusion": "SKIPPED", "isRequired": false},
                  {"__typename": "CheckRun", "name": "Build (iOS)",
                   "status": "COMPLETED", "conclusion": "SUCCESS", "isRequired": true},
                  {"__typename": "CheckRun", "name": "Optional job",
                   "status": "COMPLETED", "conclusion": "FAILURE", "isRequired": false},
                  {"__typename": "StatusContext", "context": "ci/legacy", "state": "SUCCESS", "isRequired": false}
                ]}}}}]},
                "authors": {"nodes": [{"commit": {"author": {"email": "bp+claude@onesilo.com"}}}]}
              }},
              "rateLimit": {"cost": 1, "remaining": 4859, "limit": 5000, "resetAt": "2026-09-24T20:02:09Z"}
            }
            """
    }
}

@Suite("Assembler")
struct AssemblerTests {
    private func decodeList() throws -> GraphQL.ListNode {
        let reply = try GitHubAPI.decoder.decode(GraphQL.ListReply.self, from: Data(Fixtures.list.utf8))
        return reply.search.nodes[0]
    }

    private func decodeDetail(
        copilotRequested: Bool = false,
        body: String = "### 🟢 Approval recommended\n\n**Findings:** None",
        reviewOid: String = "f326e77c0e283d2c66e7a6760691383fa94484b7",
        latestThreadResolved: Bool = true
    ) throws -> GraphQL.DetailNode {
        let json = Fixtures.detail(
            copilotRequested: copilotRequested,
            body: body,
            reviewOid: reviewOid,
            latestThreadResolved: latestThreadResolved
        )
        let reply = try GitHubAPI.decoder.decode(GraphQL.DetailReply.self, from: Data(json.utf8))
        #expect(reply.rateLimit?.remaining == 4859)
        return reply.pullRequests[0]
    }

    @Test func listNodeDecodes() throws {
        let node = try decodeList()
        #expect(node.prID == PullRequestID(owner: "onesilo", repository: "onesilo-apple", number: 375))
        #expect(node.commits.rollupState == "SUCCESS")
        #expect(node.fingerprint.contains("f326e77c"))
    }

    @Test func listOnlyAssemblyUsesCoarseState() throws {
        let pr = try #require(PullRequestAssembler.assemble(list: decodeList(), detail: nil, timeline: nil))
        #expect(pr.checks.state == .passed)
        #expect(pr.copilot.state == .none)
        #expect(pr.isDraft)
        #expect(pr.mergeState == .clean)
        #expect(pr.mergeQueue == MergeQueueEntry(position: 3, state: .awaitingChecks))
        #expect(!pr.isAgentAuthored)
        #expect(pr.diffStat == DiffStat(additions: 120, deletions: 34))
    }

    @Test func fullAssembly() throws {
        let pr = try #require(PullRequestAssembler.assemble(list: decodeList(), detail: decodeDetail(), timeline: nil))
        #expect(pr.copilot.state == .green)
        #expect(pr.copilot.findings == 0)
        #expect(!pr.copilot.isStale)
        // The open Copilot thread belongs to the older review, R1, so it does not count.
        #expect(pr.copilot.unresolvedThreads == 0)
        #expect(pr.unresolvedThreads == 1)
        #expect(pr.isAgentAuthored)
        #expect(pr.hasOfficialStackMarker)
        #expect(pr.reviewers == [ReviewerStatus(login: "alice", state: .approved, isStale: true)])

        let checks = pr.checks
        #expect(checks.state == .failed)
        #expect(checks.total == 5)
        #expect(checks.passed == 4)
        #expect(checks.failed == 1)
        #expect(checks.hasRequired)
        #expect(checks.requiredFailed == 0)
        #expect(!checks.blocksMerge)
        #expect(checks.failedNames == ["Optional job"])
    }

    @Test func openCommentOnTheLatestVerdictCounts() throws {
        let detail = try decodeDetail(body: "### 🟡 Changes recommended\n\n**Findings:** 1", latestThreadResolved: false)
        let pr = try #require(PullRequestAssembler.assemble(list: decodeList(), detail: detail, timeline: nil))
        #expect(pr.copilot.state == .yellow)
        #expect(pr.copilot.unresolvedThreads == 1)
    }

    @Test func staleCopilotReview() throws {
        let detail = try decodeDetail(reviewOid: "0f9a906db1aa7ad8413dac7aeccac3d2a883ced4")
        let pr = try #require(PullRequestAssembler.assemble(list: decodeList(), detail: detail, timeline: nil))
        #expect(pr.copilot.state == .green)
        #expect(pr.copilot.isStale)
    }

    @Test func requestedCopilotWithoutTimelineIsRequested() throws {
        let detail = try decodeDetail(copilotRequested: true)
        let pr = try #require(PullRequestAssembler.assemble(list: decodeList(), detail: detail, timeline: []))
        #expect(pr.copilot.state == .requested)
    }

    @Test func requestedCopilotWithStartEventIsInProgress() throws {
        let detail = try decodeDetail(copilotRequested: true)
        let timeline = [
            TimelineEvent(
                event: "review_requested",
                createdAt: Date(timeIntervalSince1970: 1_790_300_000),
                requestedReviewer: TimelineEvent.Reviewer(login: "Copilot", type: "Bot")
            ),
            TimelineEvent(event: "copilot_work_started", createdAt: Date(timeIntervalSince1970: 1_790_300_030)),
        ]
        let pr = try #require(PullRequestAssembler.assemble(list: decodeList(), detail: detail, timeline: timeline))
        #expect(pr.copilot.state == .inProgress)
    }

    @Test func detailQueryInlinesNumbers() {
        let query = GraphQL.detailQuery(for: [
            PullRequestID(owner: "onesilo", repository: "onesilo-apple", number: 375),
            PullRequestID(owner: "o", repository: "r", number: 7),
        ])
        #expect(query.contains("pr0: repository(owner: \"onesilo\", name: \"onesilo-apple\")"))
        #expect(query.contains("pullRequest(number: 375)"))
        #expect(query.contains("isRequired(pullRequestNumber: 7)"))
        #expect(query.contains("fragment Detail on PullRequest"))
    }
}

@Suite("StackMarkers")
struct StackMarkersTests {
    @Test func detectsGhStackFooter() {
        let body =
            "Body\n\n<sub>Stack created with <a href=\"https://github.com/github/gh-stack\">GitHub Stacks CLI</a></sub>"
        #expect(StackMarkers.isOfficial(body: body))
    }

    @Test func detectsGraphite() {
        #expect(StackMarkers.isOfficial(body: "This stack is managed by https://graphite.dev"))
    }

    @Test func plainBodyIsNotOfficial() {
        #expect(!StackMarkers.isOfficial(body: "Stacked on #321."))
        #expect(!StackMarkers.isOfficial(body: nil))
    }
}
