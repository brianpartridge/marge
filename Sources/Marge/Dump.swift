import Foundation
import MargeCore

/// `Marge --dump` fetches one snapshot, prints it as text, and exits.
///
/// Use it to check the GitHub client without the menu bar UI.
enum Dump {
    @MainActor
    static func run() async -> Int32 {
        let source = AppModel.makeSource()
        let policy = SelfReviewPolicy.default
        let marks = ReviewedHeadsStore.default().load()
        let reviewed = Set(marks.values)
        let sessions = AppModel.wantsSample ? ClaudeSessionIndex.sample : ClaudeSessionIndex.load()
        print("Claude sessions on disk: \(sessions.sessions.count)")
        do {
            let snapshot = try await source.fetchSnapshot()
            let rollup = Rollup(
                rows: snapshot.pullRequests.map { pr in
                    let phase = Phase.of(pr, policy: policy, reviewedHeads: reviewed)
                    return (phase, ListSection.of(pr, phase: phase))
                })
            print("Fetched \(snapshot.pullRequests.count) pull requests at \(snapshot.fetchedAt)")
            if let rate = snapshot.rateLimit {
                print("Rate limit: \(rate.remaining)/\(rate.limit), resets \(rate.resetAt)")
            }
            let headline = rollup.headline.map(String.init(describing:)) ?? "none"
            print("Rollup: headline=\(headline) badge=\(rollup.badge ?? "-")")
            print()
            let sorted = snapshot.pullRequests.sorted {
                ($0.id.repositoryName, $0.id.number) < ($1.id.repositoryName, $1.id.number)
            }
            for pr in sorted {
                let blocker = StackDetector.lowestUnreadyAncestor(of: pr, in: snapshot.pullRequests) {
                    Phase.of($0, policy: policy, reviewedHeads: reviewed)
                }
                describe(pr, policy: policy, reviewed: reviewed, sessions: sessions, blocker: blocker)
            }
            await pollFeedTwice()
            return 0
        } catch {
            FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }

    /// Polls the notifications feed twice: the second reply should be a free 304.
    @MainActor
    private static func pollFeedTwice() async {
        guard !AppModel.wantsSample, let api = AppModel.lastAPI else { return }
        let feed = GitHubNotificationsFeed(api: api, since: Date.now.addingTimeInterval(-3600))
        print()
        for attempt in 1...2 {
            do {
                let poll = try await feed.poll()
                let ids = poll.events.map(\.id.description).joined(separator: ", ")
                let summary = "notModified=\(poll.notModified) interval=\(Int(poll.interval))s"
                print("Feed poll \(attempt): \(summary) events=\(ids)")
            } catch {
                print("Feed poll \(attempt) failed: \(error.localizedDescription)")
            }
        }
    }

    @MainActor
    private static func describe(
        _ pr: PullRequest,
        policy: SelfReviewPolicy,
        reviewed: Set<String>,
        sessions: ClaudeSessionIndex,
        blocker: PullRequestID?
    ) {
        let phase = Phase.of(pr, policy: policy, reviewedHeads: reviewed)
        print("\(pr.id)  [\(ListSection.of(pr, phase: phase).title) / \(phase)]  \(pr.title)")
        print(
            "  draft=\(pr.isDraft) agent=\(pr.isAgentAuthored) head=\(pr.headSHA.prefix(7)) base=\(pr.baseRef)")
        var copilot = "copilot=\(pr.copilot.state)"
        if let findings = pr.copilot.findings { copilot += " findings=\(findings)" }
        if pr.copilot.isStale { copilot += " stale" }
        copilot += " open=\(pr.copilot.unresolvedThreads)"
        print("  \(copilot)")
        let reviewers = pr.reviewers.map { "\($0.login):\($0.state)\($0.isStale ? "(stale)" : "")" }
        let reviewerList = reviewers.joined(separator: ", ")
        print("  review=\(pr.reviewDecision) reviewers=[\(reviewerList)] unresolved=\(pr.unresolvedThreads)")
        let checks = pr.checks
        var ci = "ci=\(checks.state) \(checks.passed)/\(checks.total) passed"
        if checks.failed > 0 {
            ci += " failed=\(checks.failedNames.joined(separator: ",")) blocks=\(checks.blocksMerge)"
        }
        print("  \(ci)")
        print("  automerge=\(pr.autoMergeEnabled) mergeable=\(pr.mergeability) state=\(pr.mergeState)")
        if let queue = pr.mergeQueue {
            print("  queue=position \(queue.position) \(queue.state)")
        }
        if let stack = pr.stack {
            let parent = stack.parent.map(String.init(describing:)) ?? "-"
            print("  stack=\(stack.kind) \(stack.position)/\(stack.size) parent=\(parent)")
        }
        if let blocker {
            print("  muted: waits on \(blocker)")
        }
        for issue in pr.issues {
            print("  issue=\(issue.key) \(issue.url.absoluteString)")
        }
        for session in sessions.sessions(for: pr) {
            let flag = session.isArchived ? " (archived)" : ""
            print("  session=\(session.title)\(flag) \(session.link.absoluteString)")
        }
    }
}
