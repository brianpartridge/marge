import Foundation
import Testing

@testable import MargeCore

@Suite("Fleet jobs")
struct FleetJobTests {
    private func run(event: String = "pull_request", branch: String? = "feature/x", prs: [Int] = [644]) throws
        -> GitHubActionsFleet.RunsReply.Run
    {
        let json = """
            {"id": 7, "name": "Tests", "event": "\(event)", "head_branch": \(branch.map { "\"\($0)\"" } ?? "null"),
             "pull_requests": [\(prs.map { "{\"number\": \($0)}" }.joined(separator: ","))]}
            """
        return try GitHubAPI.decoder.decode(GitHubActionsFleet.RunsReply.Run.self, from: Data(json.utf8))
    }

    private func job(status: String, labels: [String], runner: String? = nil) throws
        -> GitHubActionsFleet.JobsReply.Job
    {
        let json = """
            {"id": 1, "name": "Build", "status": "\(status)",
             "labels": [\(labels.map { "\"\($0)\"" }.joined(separator: ","))],
             "runner_name": \(runner.map { "\"\($0)\"" } ?? "null"), "created_at": "2026-10-22T17:34:18Z",
             "started_at": "2026-10-22T17:40:27Z", "html_url": "https://github.com/o/r/actions/runs/7/job/1"}
            """
        return try GitHubAPI.decoder.decode(GitHubActionsFleet.JobsReply.Job.self, from: Data(json.utf8))
    }

    @Test func keepsOnlyJobsWithTheFleetLabel() throws {
        let hosted = try job(status: "in_progress", labels: ["ubuntu-latest"])
        #expect(GitHubActionsFleet.fleetJob(hosted, run: try run(), in: "o/r", label: "tartelet") == nil)
        let fleet = try job(status: "in_progress", labels: ["self-hosted", "macOS", "tartelet"], runner: "vm-1")
        let result = GitHubActionsFleet.fleetJob(fleet, run: try run(), in: "o/r", label: "tartelet")
        #expect(result?.status == .inProgress)
        #expect(result?.runnerName == "vm-1")
        #expect(result?.since == ISO8601DateFormatter().date(from: "2026-10-22T17:40:27Z"))
    }

    @Test func queuedJobsDateFromTheirCreation() throws {
        let queued = try job(status: "queued", labels: ["tartelet"], runner: "")
        let result = GitHubActionsFleet.fleetJob(queued, run: try run(), in: "o/r", label: "tartelet")
        #expect(result?.status == .queued)
        #expect(result?.runnerName == nil)
        #expect(result?.since == ISO8601DateFormatter().date(from: "2026-10-22T17:34:18Z"))
    }

    @Test func finishedJobsAreDropped() throws {
        let done = try job(status: "completed", labels: ["tartelet"], runner: "vm-1")
        #expect(GitHubActionsFleet.fleetJob(done, run: try run(), in: "o/r", label: "tartelet") == nil)
    }

    @Test func summaryNamesTheTrigger() throws {
        let queue = try run(event: "merge_group", branch: "gh-readonly-queue/main/pr-643-0f3a", prs: [])
        let onQueue = GitHubActionsFleet.fleetJob(
            try job(status: "queued", labels: ["tartelet"]), run: queue, in: "o/r", label: "tartelet")
        #expect(onQueue?.summary == "Tests › Build (merge queue #643)")
        let onPR = GitHubActionsFleet.fleetJob(
            try job(status: "queued", labels: ["tartelet"]), run: try run(), in: "o/r", label: "tartelet")
        #expect(onPR?.summary == "Tests › Build (#644)")
        let onPush = GitHubActionsFleet.fleetJob(
            try job(status: "queued", labels: ["tartelet"]), run: try run(event: "push", branch: "main", prs: []),
            in: "o/r",
            label: "tartelet")
        #expect(onPush?.summary == "Tests › Build (push on main)")
    }
}

@Suite("Fleet snapshot")
struct FleetSnapshotTests {
    @Test func countsBusyVMsAndTheBacklog() {
        let fleet = FleetSnapshot.sample
        #expect(fleet.busyCount == 3)
        #expect(fleet.queued.count == 2)
        #expect(fleet.summary == "3/3 busy · 2 queued")
        #expect(fleet.state(of: fleet.vms[2]) == .busy)
        #expect(fleet.job(on: fleet.vms[0])?.id == 1)
        #expect(fleet.elsewhere.isEmpty)
    }

    @Test func queuedJobsComeOldestFirst() {
        #expect(FleetSnapshot.sample.queued.map(\.id) == [3, 4])
    }

    @Test func summaryWithoutVMsCountsJobs() {
        let fleet = FleetSnapshot(vms: [], jobs: FleetSnapshot.sample.jobs)
        #expect(fleet.summary == "2 running · 2 queued")
        #expect(fleet.elsewhere.count == 2)
    }
}

@Suite("Tart")
struct TartTests {
    @Test func parsesTheListAndKeepsLocalVMs() throws {
        let json = """
            [{"Size": 203, "Name": "macos-runner-tahoe", "Source": "local", "State": "stopped", "Running": false},
             {"Size": 203, "Name": "macos-runner-tahoe-1", "Source": "local", "State": "running", "Running": true},
             {"Size": 222, "Name": "ghcr.io/cirruslabs/macos-runner:tahoe", "Source": "OCI",
              "State": "stopped", "Running": false}]
            """
        let vms = try TartClient.parseList(Data(json.utf8))
        #expect(vms.map(\.name) == ["macos-runner-tahoe", "macos-runner-tahoe-1"])
        #expect(vms[1].running)
    }

    @Test func fleetFollowsTarteletSettings() throws {
        let vms = try TartClient.parseList(
            Data(
                """
                [{"Name": "macos-runner-tahoe", "Source": "local", "Running": false},
                 {"Name": "macos-runner-tahoe-1", "Source": "local", "Running": true}]
                """.utf8))
        let settings = TarteletSettings.parse(virtualMachine: "virtualMachine=macos-runner-tahoe", count: 2)
        #expect(settings?.vmNames == ["macos-runner-tahoe-1", "macos-runner-tahoe-2"])
        let fleet = TartClient.fleet(from: vms, tartelet: settings)
        #expect(fleet.map(\.name) == ["macos-runner-tahoe-1", "macos-runner-tahoe-2"])
        #expect(fleet.map(\.isRunning) == [true, false])
    }

    @Test func fleetWithoutTarteletTakesNumberedVMs() throws {
        let vms = try TartClient.parseList(
            Data(
                """
                [{"Name": "base", "Source": "local", "Running": false},
                 {"Name": "base-3", "Source": "local", "Running": true},
                 {"Name": "other-vm", "Source": "local", "Running": true}]
                """.utf8))
        #expect(TartClient.fleet(from: vms, tartelet: nil).map(\.name) == ["base-3"])
    }
}

@Suite("Merge queues")
struct MergeQueuesTests {
    @Test func replyBuildsQueuesInAliasOrderAndMarksOwnEntries() throws {
        let json = """
            {"repo1": {"nameWithOwner": "o/second", "defaultBranchRef": {"name": "main"}, "mergeQueue": null},
             "repo0": {"nameWithOwner": "o/first", "defaultBranchRef": {"name": "trunk"}, "mergeQueue": {
                "url": "https://github.com/o/first/queue/trunk",
                "entries": {"nodes": [
                  {"position": 2, "state": "QUEUED", "enqueuedAt": "2026-10-22T17:30:38Z",
                   "estimatedTimeToMerge": null,
                   "pullRequest": {"number": 650, "title": "Mine", "url": "https://github.com/o/first/pull/650",
                                   "author": {"login": "me"}}},
                  {"position": 1, "state": "AWAITING_CHECKS", "enqueuedAt": "2026-10-22T17:20:38Z",
                   "estimatedTimeToMerge": 830,
                   "pullRequest": {"number": 643, "title": "Theirs", "url": "https://github.com/o/first/pull/643",
                                   "author": {"login": "sam"}}}
                ]}}},
             "viewer": {"login": "me"},
             "rateLimit": {"cost": 1, "remaining": 4900, "limit": 5000, "resetAt": "2026-10-22T18:00:00Z"}}
            """
        let reply = try GitHubAPI.decoder.decode(GraphQL.QueuesReply.self, from: Data(json.utf8))
        let queues = reply.queues
        #expect(queues.count == 1)
        #expect(queues[0].repositoryName == "o/first")
        #expect(queues[0].branch == "trunk")
        #expect(queues[0].entries.map(\.number) == [643, 650])
        #expect(queues[0].entries.map(\.isOwn) == [false, true])
        #expect(queues[0].entries[0].state == .awaitingChecks)
        #expect(queues[0].entries[0].estimatedTimeToMerge == 830)
        #expect(queues[0].estimatedDrainTime == 830)
    }

    @Test func queryAliasesEachRepository() {
        let query = GraphQL.queuesQuery(for: ["o/a", "o/b", "broken"])
        #expect(query.contains(#"repo0: repository(owner: "o", name: "a")"#))
        #expect(query.contains(#"repo1: repository(owner: "o", name: "b")"#))
        #expect(!query.contains("repo2"))
    }
}

@Suite("Fleet forecast")
struct FleetForecastTests {
    private func job(_ id: Int, _ name: String, status: FleetJobStatus, runner: String?, ago: TimeInterval) -> FleetJob
    {
        FleetJob(
            id: id, repositoryName: "o/r", workflowName: "Tests", name: name, event: "push", headBranch: "main",
            pullRequestNumbers: [], status: status, runnerName: runner, since: Date(timeIntervalSince1970: 1000 - ago),
            url: URL(string: "https://example.com/\(id)")!)
    }

    private var durations: JobDurations {
        var durations = JobDurations()
        for seconds in [500.0, 600.0, 700.0] {
            durations.record(repository: "o/r", workflow: "Tests", job: "Build", duration: seconds)
        }
        return durations
    }

    @Test func medianAndFallback() {
        let typical = durations
        let known = job(1, "Build", status: .queued, runner: nil, ago: 0)
        #expect(typical.expected(for: known) == 600)
        let unknown = job(2, "Lint", status: .queued, runner: nil, ago: 0)
        #expect(typical.expected(for: unknown) == 600)
        #expect(JobDurations.empty.expected(for: unknown) == nil)
        #expect(JobDurations.median([4, 1, 3, 2]) == 2.5)
    }

    @Test func samplesKeepTheNewestTen() {
        var durations = JobDurations()
        for seconds in 1...12 {
            durations.record(repository: "o/r", workflow: "w", job: "j", duration: TimeInterval(seconds))
        }
        #expect(durations.samples["o/r|w|j"] == (3...12).map(TimeInterval.init))
    }

    @Test func queuedJobsTakeTheFirstFreeLane() {
        let now = Date(timeIntervalSince1970: 1000)
        let fleet = FleetSnapshot(
            vms: [FleetVM(name: "vm-1", isRunning: true), FleetVM(name: "vm-2", isRunning: true)],
            jobs: [
                job(1, "Build", status: .inProgress, runner: "vm-1", ago: 500),
                job(2, "Build", status: .inProgress, runner: "vm-2", ago: 100),
                job(3, "Build", status: .queued, runner: nil, ago: 400),
                job(4, "Build", status: .queued, runner: nil, ago: 300),
                job(5, "Build", status: .queued, runner: nil, ago: 200),
            ],
            fetchedAt: now,
            durations: durations
        )
        // vm-1 frees in 100 s, vm-2 in 500 s. Each queued job runs 600 s.
        #expect(fleet.estimate(for: fleet.jobs[0])?.finishesIn == 100)
        #expect(fleet.estimate(for: fleet.jobs[1])?.finishesIn == 500)
        #expect(fleet.estimate(for: fleet.jobs[2])?.startsIn == 100)
        #expect(fleet.estimate(for: fleet.jobs[3])?.startsIn == 500)
        #expect(fleet.estimate(for: fleet.jobs[4])?.startsIn == 700)
        #expect(fleet.estimate(for: fleet.jobs[4])?.finishesIn == 1300)
        #expect(fleet.nextRunnerIn == 100)
    }

    @Test func overdueJobsStillHoldTheirLaneBriefly() {
        let now = Date(timeIntervalSince1970: 1000)
        let fleet = FleetSnapshot(
            vms: [FleetVM(name: "vm-1", isRunning: true), FleetVM(name: "vm-2", isRunning: false)],
            jobs: [
                job(1, "Build", status: .inProgress, runner: "vm-1", ago: 900),
                job(2, "Build", status: .queued, runner: nil, ago: 10),
            ],
            fetchedAt: now,
            durations: durations
        )
        #expect(fleet.estimate(for: fleet.jobs[0])?.finishesIn == 0)
        #expect(fleet.estimate(for: fleet.jobs[1])?.startsIn == FleetForecast.minimumRemaining)
    }

    @Test func idleVMsAreFreeNowAndNoHistoryMeansNoEstimates() {
        let now = Date(timeIntervalSince1970: 1000)
        let idle = FleetSnapshot(
            vms: [FleetVM(name: "vm-1", isRunning: true)],
            jobs: [job(1, "Build", status: .queued, runner: nil, ago: 10)],
            fetchedAt: now,
            durations: durations
        )
        #expect(idle.estimate(for: idle.jobs[0])?.startsIn == 0)
        let blind = FleetSnapshot(vms: idle.vms, jobs: idle.jobs, fetchedAt: now)
        #expect(blind.estimates.isEmpty)
    }

    @Test func durationCountsOnlySuccessfulFleetJobs() throws {
        func decode(_ json: String) throws -> GitHubActionsFleet.JobsReply.Job {
            try GitHubAPI.decoder.decode(GitHubActionsFleet.JobsReply.Job.self, from: Data(json.utf8))
        }
        let good = try decode(
            """
            {"id": 1, "name": "Build", "status": "completed", "conclusion": "success", "labels": ["tartelet"],
             "started_at": "2026-10-22T17:00:00Z", "completed_at": "2026-10-22T17:10:00Z",
             "html_url": "https://example.com/1"}
            """)
        #expect(GitHubActionsFleet.duration(of: good, label: "tartelet") == 600)
        let failed = try decode(
            """
            {"id": 2, "name": "Build", "status": "completed", "conclusion": "failure", "labels": ["tartelet"],
             "started_at": "2026-10-22T17:00:00Z", "completed_at": "2026-10-22T17:01:00Z",
             "html_url": "https://example.com/2"}
            """)
        #expect(GitHubActionsFleet.duration(of: failed, label: "tartelet") == nil)
        #expect(GitHubActionsFleet.duration(of: good, label: "other") == nil)
    }
}
