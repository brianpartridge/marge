import Foundation
import Testing

@testable import MargeCore

/// GitHub lists every run on the head commit. The web page shows only the latest run of each check.
@Suite("Latest check runs")
struct LatestCheckRunTests {
    /// One check run of GitHub Actions. `workflow` nil gives a check from an app without a workflow run.
    private struct Run {
        var name: String
        var conclusion: String?
        var id: Int
        var runNumber: Int = 1
        var workflow: Int? = 100
        var app: Int = 15368
        var event: String = "pull_request"
        var status: String = "COMPLETED"
        var required: Bool = false

        var json: String {
            let conclusionJSON = conclusion.map { "\"\($0)\"" } ?? "null"
            let workflowRun =
                workflow.map {
                    "{\"event\": \"\(event)\", \"runNumber\": \(runNumber), \"workflow\": {\"databaseId\": \($0)}}"
                } ?? "null"
            return """
                {"__typename": "CheckRun", "name": "\(name)", "status": "\(status)", "conclusion": \(conclusionJSON),
                 "databaseId": \(id), "isRequired": \(required),
                 "checkSuite": {"app": {"databaseId": \(app)}, "workflowRun": \(workflowRun)}}
                """
        }
    }

    private func status(_ context: String, _ state: String, at createdAt: String) -> String {
        """
        {"__typename": "StatusContext", "context": "\(context)", "state": "\(state)",
         "createdAt": "\(createdAt)", "isRequired": false}
        """
    }

    private func summary(_ contexts: [String]) throws -> CheckSummary {
        let json = """
            {"id": "PR", "number": 1, "headRefOid": "abc", "body": null,
             "reviewRequests": {"nodes": []}, "latestReviews": {"nodes": []}, "reviews": {"nodes": []},
             "reviewThreads": {"totalCount": 0, "nodes": []},
             "commits": {"nodes": [{"commit": {"statusCheckRollup": {"state": "FAILURE", "contexts": {"nodes": [
               \(contexts.joined(separator: ",\n"))
             ]}}}}]},
             "authors": {"nodes": []}}
            """
        let detail = try GitHubAPI.decoder.decode(GraphQL.DetailNode.self, from: Data(json.utf8))
        return PullRequestAssembler.checkSummary(detail: detail, rollupState: "FAILURE")
    }

    private func summary(_ runs: [Run]) throws -> CheckSummary {
        try summary(runs.map(\.json))
    }

    @Test func aLaterRunReplacesAFailedRunAndACancelledRun() throws {
        let checks = try summary([
            Run(name: "Build (macOS)", conclusion: "FAILURE", id: 11, runNumber: 1, required: true),
            Run(name: "Change gate", conclusion: "CANCELLED", id: 10, runNumber: 1),
            Run(name: "Build (macOS)", conclusion: "SUCCESS", id: 21, runNumber: 2, required: true),
            Run(name: "Change gate", conclusion: "SUCCESS", id: 20, runNumber: 2),
            Run(name: "Build (macOS)", conclusion: "SUCCESS", id: 31, runNumber: 3, required: true),
            Run(name: "Change gate", conclusion: "SUCCESS", id: 30, runNumber: 3),
        ])
        #expect(checks.state == .passed)
        #expect(checks.total == 2)
        #expect(checks.passed == 2)
        #expect(checks.failed == 0)
        #expect(checks.requiredFailed == 0)
        #expect(checks.failedNames.isEmpty)
    }

    @Test func aLaterFailureReplacesAnEarlierSuccessInAnyListOrder() throws {
        let checks = try summary([
            Run(name: "Build", conclusion: "FAILURE", id: 20, runNumber: 2),
            Run(name: "Build", conclusion: "SUCCESS", id: 10, runNumber: 1),
        ])
        #expect(checks.state == .failed)
        #expect(checks.total == 1)
        #expect(checks.failedNames == ["Build"])
    }

    /// A job that is cancelled before its start has no start time. The order does not use one.
    @Test func aRerunReplacesARunThatWasCancelledBeforeItsStart() throws {
        let checks = try summary([
            Run(name: "Build", conclusion: "SUCCESS", id: 20, runNumber: 2),
            Run(name: "Build", conclusion: "CANCELLED", id: 10, runNumber: 1),
        ])
        #expect(checks.state == .passed)
        #expect(checks.failed == 0)
    }

    /// An older workflow run can create or start a job after the newer run does.
    @Test func theNewerWorkflowRunWinsWhenTheOlderRunMadeItsJobLater() throws {
        let checks = try summary([
            Run(name: "Build", conclusion: "SUCCESS", id: 20, runNumber: 2),
            Run(name: "Build", conclusion: "FAILURE", id: 25, runNumber: 1),
        ])
        #expect(checks.state == .passed)
        #expect(checks.failed == 0)
    }

    @Test func aNewAttemptInTheSameWorkflowRunReplacesTheOldAttempt() throws {
        let checks = try summary([
            Run(name: "Build", conclusion: "FAILURE", id: 10, runNumber: 4),
            Run(name: "Build", conclusion: nil, id: 30, runNumber: 4, status: "QUEUED"),
        ])
        #expect(checks.state == .queued)
        #expect(checks.failed == 0)
        #expect(checks.pending == 1)
    }

    @Test func aLaterCheckFromAnAppWithoutAWorkflowReplacesItsEarlierCheck() throws {
        let checks = try summary([
            Run(name: "scan", conclusion: "FAILURE", id: 10, workflow: nil, app: 7),
            Run(name: "scan", conclusion: "SUCCESS", id: 20, workflow: nil, app: 7),
        ])
        #expect(checks.total == 1)
        #expect(checks.state == .passed)
    }

    @Test func theSameJobNameInAnotherWorkflowOrEventStaysSeparate() throws {
        let checks = try summary([
            Run(name: "build", conclusion: "FAILURE", id: 10, workflow: 100, required: true),
            Run(name: "build", conclusion: "SUCCESS", id: 20, workflow: 200),
            Run(name: "build", conclusion: "SUCCESS", id: 30, workflow: 200, event: "push"),
        ])
        #expect(checks.total == 3)
        #expect(checks.failed == 1)
        #expect(checks.requiredFailed == 1)
        #expect(checks.state == .failed)
    }

    @Test func theSameCheckNameFromAnotherAppStaysSeparate() throws {
        let checks = try summary([
            Run(name: "scan", conclusion: "FAILURE", id: 10, workflow: nil, app: 7, required: true),
            Run(name: "scan", conclusion: "SUCCESS", id: 20, workflow: nil, app: 8),
        ])
        #expect(checks.total == 2)
        #expect(checks.requiredFailed == 1)
        #expect(checks.state == .failed)
    }

    @Test func aLaterStatusReplacesAnEarlierStatusOfTheSameContext() throws {
        let checks = try summary([
            status("ci/legacy", "FAILURE", at: "2026-12-10T21:00:00Z"),
            status("ci/legacy", "SUCCESS", at: "2026-12-10T21:10:00Z"),
            status("ci/other", "SUCCESS", at: "2026-12-10T21:00:00Z"),
        ])
        #expect(checks.total == 2)
        #expect(checks.state == .passed)
    }

    @Test func aStatusAndACheckRunWithTheSameNameStaySeparate() throws {
        let checks = try summary([
            status("build", "FAILURE", at: "2026-12-10T21:00:00Z"),
            Run(name: "build", conclusion: "SUCCESS", id: 20, workflow: nil).json,
        ])
        #expect(checks.total == 2)
        #expect(checks.state == .failed)
    }

    @Test func theDetailQueryAsksForTheFieldsThatOrderTheRuns() {
        let query = GraphQL.detailQuery(for: [PullRequestID(owner: "o", repository: "r", number: 7)])
        #expect(query.contains("databaseId"))
        #expect(query.contains("createdAt"))
        #expect(
            query.contains("checkSuite { app { databaseId } workflowRun { event runNumber workflow { databaseId } } }"))
    }
}
