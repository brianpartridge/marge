import Foundation
import Testing

@testable import MargeCore

/// GitHub lists every run on the head commit. The web page shows only the latest run of each check.
@Suite("Latest check runs")
struct LatestCheckRunTests {
    private func run(
        _ name: String,
        _ conclusion: String?,
        at startedAt: String?,
        workflow: String = "Tests",
        event: String = "pull_request",
        status: String = "COMPLETED",
        required: Bool = false
    ) -> String {
        let conclusionJSON = conclusion.map { "\"\($0)\"" } ?? "null"
        let startedJSON = startedAt.map { "\"\($0)\"" } ?? "null"
        return """
            {"__typename": "CheckRun", "name": "\(name)", "status": "\(status)", "conclusion": \(conclusionJSON),
             "startedAt": \(startedJSON), "isRequired": \(required),
             "checkSuite": {"workflowRun": {"event": "\(event)", "workflow": {"name": "\(workflow)"}}}}
            """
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

    @Test func aLaterRunReplacesAFailedRunAndACancelledRun() throws {
        let checks = try summary([
            run("Build (macOS)", "FAILURE", at: "2026-12-10T21:43:58Z", required: true),
            run("Change gate", "CANCELLED", at: "2026-12-10T21:38:55Z"),
            run("Build (macOS)", "SUCCESS", at: "2026-12-10T21:44:16Z", required: true),
            run("Change gate", "SUCCESS", at: "2026-12-10T21:44:07Z"),
            run("Build (macOS)", "SUCCESS", at: "2026-12-10T21:57:31Z", required: true),
            run("Change gate", "SUCCESS", at: "2026-12-10T21:57:22Z"),
        ])
        #expect(checks.state == .passed)
        #expect(checks.total == 2)
        #expect(checks.passed == 2)
        #expect(checks.failed == 0)
        #expect(checks.requiredFailed == 0)
        #expect(checks.failedNames.isEmpty)
    }

    @Test func aLaterFailureReplacesAnEarlierSuccess() throws {
        let checks = try summary([
            run("Build", "FAILURE", at: "2026-12-10T22:00:00Z"),
            run("Build", "SUCCESS", at: "2026-12-10T21:00:00Z"),
        ])
        #expect(checks.state == .failed)
        #expect(checks.total == 1)
        #expect(checks.failedNames == ["Build"])
    }

    @Test func aRunThatIsNotStartedReplacesAFinishedRun() throws {
        let checks = try summary([
            run("Build", "FAILURE", at: "2026-12-10T21:00:00Z"),
            run("Build", nil, at: nil, status: "QUEUED"),
        ])
        #expect(checks.state == .queued)
        #expect(checks.failed == 0)
        #expect(checks.pending == 1)
    }

    @Test func theSameJobNameInAnotherWorkflowOrEventStaysSeparate() throws {
        let checks = try summary([
            run("build", "FAILURE", at: "2026-12-10T21:00:00Z", workflow: "Lint"),
            run("build", "SUCCESS", at: "2026-12-10T21:05:00Z", workflow: "Tests"),
            run("build", "SUCCESS", at: "2026-12-10T21:06:00Z", workflow: "Tests", event: "push"),
        ])
        #expect(checks.total == 3)
        #expect(checks.failed == 1)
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

    @Test func theDetailQueryAsksForTheFieldsThatOrderTheRuns() {
        let query = GraphQL.detailQuery(for: [PullRequestID(owner: "o", repository: "r", number: 7)])
        #expect(query.contains("startedAt"))
        #expect(query.contains("createdAt"))
        #expect(query.contains("checkSuite { workflowRun { event workflow { name } } }"))
    }
}
