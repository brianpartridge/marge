import Foundation
import MargeCore

/// `Marge --dump` fetches one snapshot, prints it as text, and exits.
///
/// Use it to check the GitHub client without the menu bar UI.
enum Dump {
    @MainActor
    static func run() async -> Int32 {
        RunnersTokenStore.disablePromptsWhenHeadless()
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
            describeQueues(snapshot.mergeQueues)
            await describeFleet(repositories: Set(snapshot.pullRequests.map(\.id.repositoryName)).sorted())
            await describeQuotas(repositories: Set(snapshot.pullRequests.map(\.id.repositoryName)).sorted())
            await pollFeedTwice()
            return 0
        } catch {
            FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }

    private static func describeQueues(_ queues: [RepositoryMergeQueue]) {
        print()
        if queues.isEmpty {
            print("Merge queues: none")
        }
        for queue in queues {
            print("Merge queue \(queue.repositoryName) (\(queue.branch)): \(queue.entries.count) entries")
            for entry in queue.entries {
                let eta = entry.estimatedTimeToMerge.map { "eta=\(Int($0))s" } ?? "eta=-"
                let waited = Int(Date.now.timeIntervalSince(entry.enqueuedAt))
                let who = entry.isOwn ? "\(entry.author) (you)" : entry.author
                print("  \(entry.position). #\(entry.number) \(entry.state) by \(who) waited=\(waited)s \(eta)")
                print("     \(entry.title)")
            }
        }
    }

    /// One quota poll: each account's Actions minutes this month.
    @MainActor
    private static func describeQuotas(repositories: [String]) async {
        print()
        let now = Date.now
        if AppModel.wantsSample {
            for reading in QuotaBoard.sample(now: now).readings {
                print("Quota: \(reading.line(now: now)) (sample)")
            }
            return
        }
        guard let api = AppModel.lastAPI else { return }
        let owners = Set(repositories.compactMap { $0.split(separator: "/").first.map(String.init) }).sorted()
        let included = IncludedMinutes.parse(
            UserDefaults.standard.string(forKey: SettingsKey.actionsIncludedMinutes) ?? "")
        let runnersAPI = RunnersTokenStore.openedToken.map { GitHubAPI(tokenProvider: StaticTokenProvider($0)) }
        let reader = GitHubActionsQuota(apis: [runnersAPI, api].compactMap { $0 }, included: included)
        var readings = await reader.readings(owners: owners, now: now)
        if UserDefaults.standard.bool(forKey: SettingsKey.xcodeCloudQuotaEnabled) {
            let asc = AppModel.ascClient
            readings.append(await Task.detached { asc.reading(now: now) }.value)
        }
        for reading in readings {
            let level = reading.usage.map { " [\($0.level(now: now))]" } ?? ""
            print("Quota: \(reading.line(now: now))\(level)")
        }
    }

    /// One fleet poll: the jobs from GitHub and the VMs from Tart.
    @MainActor
    private static func describeFleet(repositories: [String]) async {
        print()
        if AppModel.wantsSample {
            print("Fleet: \(FleetSnapshot.sample.summary) (sample)")
            return
        }
        guard let api = AppModel.lastAPI else { return }
        let tart = TartClient()
        let host = AppModel.readFleetHost()
        let vms = host.isSpare ? [] : (try? tart.listVirtualMachines()).map { host.localLanes(from: $0) } ?? []
        print("Tartelet: \(hostSummary(host))")
        do {
            let runnersAPI = await RunnersTokenStore.load().map { GitHubAPI(tokenProvider: StaticTokenProvider($0)) }
            let client = GitHubActionsFleet(api: api, runnersAPI: runnersAPI)
            let jobs = try await client.jobs(in: repositories)
            let runners = await client.runners(in: repositories)
            describeRunners(runners)
            let durations = await client.durations
            let fleet = FleetSnapshot(
                vms: host.lanes(local: vms, runners: runners.runners), jobs: jobs,
                hasRunnerList: !runners.runners.isEmpty, durations: durations)
            print("Fleet: \(fleet.summary), run-time history for \(durations.samples.count) jobs")
            func describe(_ job: FleetJob) -> String {
                var text = "\(job.summary) since \(job.since.map(String.init(describing:)) ?? "-")"
                if let estimate = fleet.estimate(for: job) {
                    text += " [typical \(Int(estimate.expected))s, starts in \(Int(estimate.startsIn))s,"
                    text += " done in \(Int(estimate.finishesIn))s]"
                }
                return text
            }
            for vm in fleet.vms {
                print("  \(vm.name): \(fleet.job(on: vm).map(describe) ?? fleet.state(of: vm).title)")
            }
            for job in fleet.elsewhere {
                print("  \(job.runnerName ?? "other runner"): \(describe(job))")
            }
            for job in fleet.queued {
                print("  queued: \(describe(job))")
            }
            if let budget = await api.lastRESTRateLimit {
                print("REST budget: \(budget.remaining)/\(budget.limit)")
            }
        } catch {
            print("Fleet poll failed: \(error.localizedDescription)")
        }
    }

    /// `2 x macos-runner, running, starts VMs on launch`, and the spare note for a spare host.
    private static func hostSummary(_ host: FleetHost) -> String {
        guard let tartelet = host.tartelet else { return "not configured" }
        var parts = ["\(tartelet.count) x \(tartelet.templateName)"]
        parts.append(host.tarteletIsRunning ? "running" : "not running")
        parts.append(tartelet.startsOnLaunch ? "starts VMs on launch" : "does not start VMs on launch")
        var text = parts.joined(separator: ", ")
        if host.isSpare {
            text += ". \(FleetHost.spareNote)"
        }
        return text
    }

    /// The runner list, its source or refusal, and any keychain problem with the token.
    @MainActor
    private static func describeRunners(_ runners: GitHubActionsFleet.RunnersReport) {
        print("Runners: \(runners.note ?? "none asked")")
        if let problem = RunnersTokenStore.lastProblem {
            print("  \(problem)")
        }
        for runner in runners.runners {
            let state = runner.isOnline ? (runner.isBusy ? "busy" : "online") : "offline"
            print("  \(runner.name): \(state), labels \(runner.labels.joined(separator: ",")), \(runner.scope)")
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
