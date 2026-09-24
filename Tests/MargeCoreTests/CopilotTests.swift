import Foundation
import Testing

@testable import MargeCore

@Suite("CopilotOverview")
struct CopilotOverviewTests {
    @Test func parsesCurrentFormatWithFindings() {
        let body = """
            <!-- ccr-overview-v2 -->

            ## Copilot review overview

            ### 🟡 Changes recommended

            The updated guidance contains inaccurate claims.

            **Review effort:** Balanced
            **Findings:** 2 <picture>...</picture>
            """
        let overview = CopilotOverview.parse(body)
        #expect(overview?.verdict == .yellow)
        #expect(overview?.findings == 2)
    }

    @Test func parsesApprovalWithNoFindings() {
        let body = """
            <!-- ccr-overview-v2 -->

            ## Copilot review overview

            ### 🟢 Approval recommended

            **Review effort:** Balanced
            **Findings:** None
            """
        let overview = CopilotOverview.parse(body)
        #expect(overview?.verdict == .green)
        #expect(overview?.findings == 0)
    }

    @Test func parsesCloserLook() {
        #expect(CopilotOverview.parse("### 🔵 Needs a closer look\n\nSomething.")?.verdict == .blue)
    }

    @Test func parsesRed() {
        #expect(CopilotOverview.parse("### 🔴 Changes required\n")?.verdict == .red)
    }

    @Test func parsesLegacyFormatWithoutMarker() {
        let body = "### 🟡 Changes recommended\n\nXcode selection may choose an older prerelease.\n\n<details>"
        let overview = CopilotOverview.parse(body)
        #expect(overview?.verdict == .yellow)
        #expect(overview?.findings == nil)
    }

    @Test func parsesLegacyNoCommentsBody() {
        let body = "Copilot reviewed 3 out of 3 changed files in this pull request and generated no comments."
        #expect(CopilotOverview.parse(body)?.verdict == .green)
    }

    @Test func unknownBodyIsNil() {
        #expect(CopilotOverview.parse("LGTM") == nil)
        #expect(CopilotOverview.parse(nil) == nil)
    }
}

@Suite("Copilot timeline")
struct CopilotTimelineTests {
    private func event(_ name: String, at seconds: TimeInterval, reviewer: String? = nil) -> TimelineEvent {
        TimelineEvent(
            event: name,
            createdAt: Date(timeIntervalSince1970: seconds),
            requestedReviewer: reviewer.map { TimelineEvent.Reviewer(login: $0, type: "Bot") }
        )
    }

    @Test func startedAfterRequestIsInProgress() {
        let events = [
            event("review_requested", at: 100, reviewer: "Copilot"),
            event("copilot_work_started", at: 130),
        ]
        #expect(Copilot.hasStartedWork(after: nil, events: events))
    }

    @Test func requestAfterStartIsNotInProgress() {
        let events = [
            event("copilot_work_started", at: 100),
            event("review_requested", at: 130, reviewer: "Copilot"),
        ]
        #expect(!Copilot.hasStartedWork(after: nil, events: events))
    }

    @Test func startBeforeLatestReviewIsNotInProgress() {
        let events = [
            event("review_requested", at: 100, reviewer: "Copilot"),
            event("copilot_work_started", at: 130),
        ]
        #expect(!Copilot.hasStartedWork(after: Date(timeIntervalSince1970: 200), events: events))
    }

    @Test func secondRoundTracksLatestRequest() {
        let events = [
            event("review_requested", at: 100, reviewer: "Copilot"),
            event("copilot_work_started", at: 130),
            event("review_requested", at: 500, reviewer: "Copilot"),
            event("copilot_work_started", at: 540),
        ]
        #expect(Copilot.hasStartedWork(after: Date(timeIntervalSince1970: 200), events: events))
    }

    @Test func decodesRESTShape() throws {
        let json = """
            [
              {"event": "review_requested", "created_at": "2026-09-24T19:00:01Z",
               "requested_reviewer": {"login": "Copilot", "type": "Bot"}},
              {"event": "copilot_work_started", "created_at": "2026-09-24T19:00:37Z", "commit_id": null},
              {"event": "committed", "sha": "abc"}
            ]
            """
        let events = try GitHubAPI.decoder.decode([TimelineEvent].self, from: Data(json.utf8))
        #expect(events.count == 3)
        #expect(events[0].requestedReviewer?.login == "Copilot")
        #expect(events[1].event == "copilot_work_started")
        #expect(events[2].createdAt == nil)
        #expect(Copilot.hasStartedWork(after: nil, events: events))
    }
}
