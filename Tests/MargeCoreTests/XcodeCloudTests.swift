import Foundation
import Testing

@testable import MargeCore

@Suite("Xcode Cloud quota")
struct XcodeCloudTests {
    private let now = Date(timeIntervalSince1970: 1_796_860_800)  // 2026-12-10 00:00 UTC

    @Test func theSummaryMapsToAQuota() throws {
        let json = """
            {"plan":{"name":"Xcode Cloud 25 Hours","reset_date":"2027-01-01",
              "reset_date_time":"2027-01-01T08:00:00Z","available":1200,"used":300,"total":1500},
             "links":{"manage":"https://example.com"}}
            """
        let quota = try AscClient.parseSummary(Data(json.utf8), now: now)
        #expect(quota.provider == .xcodeCloud)
        #expect(quota.account == "Xcode Cloud 25 Hours")
        #expect(quota.used == 300)
        #expect(quota.included == 1500)
        #expect(quota.resetsAt == Date(timeIntervalSince1970: 1_798_790_400))  // 2027-01-01 08:00 UTC
        #expect(quota.periodStart == Date(timeIntervalSince1970: 1_796_112_000))  // 2026-12-01 08:00 UTC
        #expect(quota.amount == "300 of 1,500 min (20%)")
        #expect(quota.level(now: now) == .ok)
    }

    @Test func theResetDayStandsInForTheResetTime() throws {
        let json = #"{"plan":{"reset_date":"2027-01-01","available":0,"used":1500}}"#
        let quota = try AscClient.parseSummary(Data(json.utf8), now: now)
        #expect(quota.account == "Xcode Cloud")
        #expect(quota.included == 1500)
        #expect(quota.resetsAt == Date(timeIntervalSince1970: 1_798_761_600))  // 2027-01-01 00:00 UTC
        #expect(quota.level(now: now) == .critical)
    }

    @Test func aMissingResetUsesTheCalendarMonth() throws {
        let quota = try AscClient.parseSummary(Data(#"{"plan":{"used":5}}"#.utf8), now: now)
        #expect(quota.included == nil)
        #expect(quota.resetsAt == GitHubActionsQuota.month(containing: now).end)
    }

    @Test func anUnreadableReplyNamesTheProblem() {
        #expect(throws: AscError.self) {
            try AscClient.parseSummary(Data("[]".utf8), now: now)
        }
    }

    @Test func aMissingSessionAsksForASignIn() {
        let error = AscError.failed(status: 1, message: "no Apple web session is cached")
        #expect(AscClient.problem(for: error).contains("asc web auth login"))
        let other = AscError.failed(status: 1, message: "rate limited")
        #expect(AscClient.problem(for: other) == "asc: rate limited")
    }

    @Test func theFirstLineDropsTheErrorPrefix() {
        let text = "Error: no Apple web session is cached\nHint: run asc web auth login"
        #expect(AscClient.firstLine(Data(text.utf8)) == "no Apple web session is cached")
    }

    @Test func theAppleAccountScopesTheSession() {
        #expect(!AscClient().summaryArguments.contains("--apple-id"))
        let scoped = AscClient(appleID: " me@example.com ").summaryArguments
        #expect(scoped.suffix(2) == ["--apple-id", "me@example.com"])
        #expect(AscClient(path: "").path == AscClient.defaultPath)
    }

    @Test func aMissingBinaryNamesThePath() {
        let reading = AscClient(path: "/nonexistent/asc").reading(now: now)
        #expect(reading.usage == nil)
        #expect(reading.problem?.contains("/nonexistent/asc") == true)
    }
}
