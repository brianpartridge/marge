import Foundation
import Testing

@testable import MargeCore

/// Shaped like a real file from the Claude desktop app, trimmed.
private let sessionFile = """
    {
      "sessionId": "local_5b686bcf-18ae-4c88-871b-edb6581fcc5a",
      "cliSessionId": "623468cd-203b-4252-a912-c706edc9ac53",
      "cwd": "/Users/bp/Development/onesilo-apple/.claude/worktrees/ci-runner-fallback-94c029",
      "branch": "claude/subclassing-protocol-audit-5fe224",
      "lastActivityAt": 1790285710966,
      "isArchived": false,
      "title": "Subclassing to protocol refactoring audit",
      "prs": [
        {"prNumber": "376", "repo": "onesilo/onesilo-apple", "host": "github.com", "provider": "github",
         "url": "https://github.com/onesilo/onesilo-apple/pull/376", "branch": "test/bp/user-flag-loader",
         "state": "MERGED", "own": true, "baseRef": "main", "autoFix": true},
        {"prNumber": 383, "repo": "onesilo/onesilo-apple", "branch": "refactor/bp/session-token-provider",
         "state": "OPEN"},
        {"repo": "onesilo/onesilo-apple", "branch": "no-number"}
      ],
      "completedTurns": 216
    }
    """

private func pr(number: Int, repository: String = "onesilo-apple", head: String) -> PullRequest {
    PullRequest(
        id: PullRequestID(owner: "onesilo", repository: repository, number: number),
        title: "PR \(number)",
        url: URL(string: "https://github.com/onesilo/\(repository)/pull/\(number)")!,
        author: "me",
        headRef: head,
        headSHA: "sha-\(number)"
    )
}

@Suite("ClaudeSessionIndex")
struct ClaudeSessionIndexTests {
    @Test func parsesRealShape() throws {
        let session = try #require(ClaudeSessionIndex.parse(Data(sessionFile.utf8)))
        #expect(session.id == "local_5b686bcf-18ae-4c88-871b-edb6581fcc5a")
        #expect(session.title == "Subclassing to protocol refactoring audit")
        #expect(session.branch == "claude/subclassing-protocol-audit-5fe224")
        #expect(!session.isArchived)
        #expect(session.lastActivityAt == Date(timeIntervalSince1970: 1_790_285_710.966))
        #expect(session.pullRequests.map(\.number) == [376, 383])
        #expect(session.link.absoluteString == "claude://claude.ai/epitaxy/local_5b686bcf-18ae-4c88-871b-edb6581fcc5a")
    }

    @Test func rejectsFilesWithoutSessionId() {
        #expect(ClaudeSessionIndex.parse(Data("{\"title\": \"x\"}".utf8)) == nil)
        #expect(ClaudeSessionIndex.parse(Data("not json".utf8)) == nil)
    }

    @Test func loadsDirectoryAndSkipsOtherFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "marge-sessions-\(UUID().uuidString)")
        let nested = directory.appending(path: "org").appending(path: "user")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data(sessionFile.utf8).write(to: nested.appending(path: "local_5b686bcf.json"))
        try Data("{}".utf8).write(to: nested.appending(path: "local_broken.json"))
        try Data(sessionFile.utf8).write(to: nested.appending(path: "other.json"))
        defer { try? FileManager.default.removeItem(at: directory) }

        let index = ClaudeSessionIndex.load(from: directory)
        #expect(index.sessions.count == 1)
        #expect(ClaudeSessionIndex.load(from: directory.appending(path: "missing")).sessions.isEmpty)
    }

    @Test func matchesByPullRequestNumber() throws {
        let session = try #require(ClaudeSessionIndex.parse(Data(sessionFile.utf8)))
        let index = ClaudeSessionIndex(sessions: [session])
        #expect(index.sessions(for: pr(number: 383, head: "anything")).map(\.id) == [session.id])
        #expect(index.sessions(for: pr(number: 383, repository: "other", head: "anything")).isEmpty)
    }

    @Test func fallsBackToBranchInSameRepository() {
        let onBranch = ClaudeSession(id: "local_a", title: "A", branch: "feature/x")
        let elsewhere = ClaudeSession(
            id: "local_b",
            title: "B",
            branch: "feature/x",
            pullRequests: [ClaudeSessionPullRequest(repository: "someone/else", number: 1)]
        )
        let index = ClaudeSessionIndex(sessions: [onBranch, elsewhere])
        #expect(index.sessions(for: pr(number: 9, head: "feature/x")).map(\.id) == ["local_a"])
        #expect(index.sessions(for: pr(number: 9, head: "feature/y")).isEmpty)
    }

    @Test func sortsOpenSessionsFirstThenRecent() {
        let repository = "onesilo/onesilo-apple"
        let link = ClaudeSessionPullRequest(repository: repository, number: 7)
        let old = ClaudeSession(
            id: "old", title: "old", lastActivityAt: Date(timeIntervalSince1970: 1), pullRequests: [link])
        let new = ClaudeSession(
            id: "new", title: "new", lastActivityAt: Date(timeIntervalSince1970: 2), pullRequests: [link])
        let archived = ClaudeSession(
            id: "archived",
            title: "archived",
            lastActivityAt: Date(timeIntervalSince1970: 3),
            isArchived: true,
            pullRequests: [link]
        )
        let index = ClaudeSessionIndex(sessions: [archived, old, new])
        #expect(index.sessions(for: pr(number: 7, head: "h")).map(\.id) == ["new", "old", "archived"])
    }

    @Test func sampleIndexMatchesSampleData() {
        let index = ClaudeSessionIndex.sample
        let stackBottom = PullRequest.samples.first { $0.id.number == 105 }!
        #expect(
            index.sessions(for: stackBottom).map(\.title) == [
                "Model extraction stack", "Older model extraction attempt",
            ])
    }
}
