import Foundation
import Testing

@testable import MargeCore

@Suite("Fleet runners")
struct FleetRunnerTests {
    private func runner(
        _ id: Int, _ name: String, online: Bool = true, busy: Bool = false, labels: [String] = ["tartelet"]
    ) -> FleetRunner {
        FleetRunner(id: id, name: name, isOnline: online, isBusy: busy, labels: labels, scope: "organization acme")
    }

    private func job(_ id: Int, runner: String?, status: FleetJobStatus = .inProgress) -> FleetJob {
        FleetJob(
            id: id, repositoryName: "acme/app", workflowName: "Tests", name: "Build", event: "push", headBranch: "main",
            pullRequestNumbers: [], status: status, runnerName: runner, since: .now.addingTimeInterval(-60),
            url: URL(string: "https://github.com/acme/app/actions/runs/1/job/\(id)")!)
    }

    @Test func replyKeepsOnlyRunnersWithTheFleetLabel() throws {
        let json = #"""
            {"total_count": 2, "runners": [
              {"id": 7, "name": "mac-1", "os": "macOS", "status": "online", "busy": true,
               "labels": [{"id": 1, "name": "self-hosted", "type": "read-only"},
                          {"id": 2, "name": "tartelet", "type": "custom"}]},
              {"id": 8, "name": "linux-1", "os": "Linux", "status": "offline", "busy": false,
               "labels": [{"id": 1, "name": "self-hosted", "type": "read-only"}]}
            ]}
            """#
        let reply = try JSONDecoder().decode(GitHubActionsFleet.RunnersReply.self, from: Data(json.utf8))
        let runners = reply.runners.compactMap {
            GitHubActionsFleet.fleetRunner($0, scope: "organization acme", label: "tartelet")
        }
        #expect(runners.map(\.name) == ["mac-1"])
        #expect(runners[0].isOnline && runners[0].isBusy)
        #expect(runners[0].labels == ["self-hosted", "tartelet"])
    }

    @Test func refusalReasonQuotesGitHubAndHintsTheToken() {
        let body = #"{"message": "You must be an org admin.", "status": "403"}"#
        let viaGH = GitHubActionsFleet.refusalReason(
            scope: "organization acme", status: 403, body: body, usesRunnersToken: false)
        #expect(viaGH.hasPrefix("organization acme: You must be an org admin. (set a runners token in Settings"))
        let viaToken = GitHubActionsFleet.refusalReason(
            scope: "organization acme", status: 403, body: body, usesRunnersToken: true)
        #expect(viaToken.hasSuffix("(the runners token needs read access to the organization's self-hosted runners)"))
        let repo = GitHubActionsFleet.refusalReason(
            scope: "repository acme/app", status: 404, body: "not json", usesRunnersToken: false)
        #expect(repo == "repository acme/app: HTTP 404")
    }

    @Test func mergeJoinsLocalVMsByNameThenAddsOtherHosts() {
        let local = [FleetVM(name: "mac-1", isRunning: true), FleetVM(name: "mac-2", isRunning: false)]
        let runners = [runner(3, "mini-2", busy: true), runner(1, "mac-1", busy: true), runner(4, "mini-1")]
        let lanes = FleetVM.merge(local: local, runners: runners)
        #expect(lanes.map(\.name) == ["mac-1", "mac-2", "mini-1", "mini-2"])
        #expect(lanes.map(\.isLocal) == [true, true, false, false])
        #expect(lanes[0].isOnline == true && lanes[0].isBusy)
        #expect(lanes[1].isOnline == nil && !lanes[1].isBusy)
        #expect(lanes[2].isRunning && lanes[3].isBusy)
    }

    @Test func stateFollowsTheJobThenGitHubThenTart() {
        let local = [FleetVM(name: "mac-1", isRunning: true), FleetVM(name: "mac-2", isRunning: true)]
        let runners = [
            runner(1, "mac-1", busy: true), runner(3, "mini-1", busy: true), runner(4, "mini-2", online: false),
        ]
        let lanes = FleetVM.merge(local: local + [FleetVM(name: "mac-3", isRunning: false)], runners: runners)
        let fleet = FleetSnapshot(vms: lanes, jobs: [job(10, runner: "mac-1")], hasRunnerList: true)
        #expect(fleet.state(of: lanes[0]) == .running(fleet.jobs[0]))
        #expect(fleet.state(of: lanes[1]) == .starting)
        #expect(fleet.state(of: lanes[2]) == .stopped)
        #expect(fleet.state(of: lanes[3]) == .busy)
        #expect(fleet.state(of: lanes[4]) == .offline)
        #expect(fleet.busyCount == 2)
        #expect(fleet.hasDownLane)
        #expect(fleet.summary == "2/5 busy")

        let withoutList = FleetSnapshot(vms: local, jobs: [])
        #expect(withoutList.state(of: local[1]) == .idle)
        #expect(!withoutList.hasDownLane)
    }

    @Test func idleRunnerOnAnotherHostIsIdle() {
        let fleet = FleetSnapshot(vms: FleetVM.merge(local: [], runners: [runner(4, "mini-1")]), jobs: [])
        #expect(fleet.state(of: fleet.vms[0]) == .idle)
        #expect(fleet.summary == "0/1 busy")
    }

    @Test func forecastFreesStartingAndBusyLanesAfterTheMinimum() {
        var durations = JobDurations()
        durations.record(repository: "acme/app", workflow: "Tests", job: "Build", duration: 600)
        let local = [FleetVM(name: "mac-1", isRunning: true)]
        let runners = [runner(3, "mini-1", busy: true)]
        let lanes = FleetVM.merge(local: local, runners: runners)
        let queued = [job(20, runner: nil, status: .queued), job(21, runner: nil, status: .queued)]
        let fleet = FleetSnapshot(vms: lanes, jobs: queued, hasRunnerList: true, durations: durations)
        #expect(fleet.state(of: lanes[0]) == .starting)
        #expect(fleet.estimate(for: queued[0])?.startsIn == FleetForecast.minimumRemaining)
        #expect(fleet.estimate(for: queued[1])?.startsIn == FleetForecast.minimumRemaining)
    }
}
