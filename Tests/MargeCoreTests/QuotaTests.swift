import Foundation
import Testing

@testable import MargeCore

@Suite("CI quotas")
struct QuotaTests {
    /// December 2026 in UTC: 31 days.
    private let month = GitHubActionsQuota.month(containing: Date(timeIntervalSince1970: 1_796_860_800))
    private let day: TimeInterval = 24 * 3600

    private func usage(used: Double, included: Double? = 2000, billed: Double = 0) -> QuotaUsage {
        QuotaUsage(
            provider: .githubActions, account: "acme", used: used, included: included, billed: billed,
            periodStart: month.start, resetsAt: month.end)
    }

    @Test func underTheWatchFractionAndOnPaceIsOK() {
        let now = month.start + 15 * day
        #expect(usage(used: 500).level(now: now) == .ok)
    }

    @Test func theWatchFractionWatches() {
        let late = month.start + 30 * day
        #expect(usage(used: 1499).level(now: late) == .ok)
        #expect(usage(used: 1500).level(now: late) == .watch)
    }

    @Test func theCriticalFractionIsCritical() {
        let late = month.start + 30 * day
        #expect(usage(used: 1799).level(now: late) == .watch)
        #expect(usage(used: 1800).level(now: late) == .critical)
        #expect(usage(used: 2500).level(now: late) == .critical)
    }

    @Test func billedMinutesAreCriticalEvenWithoutAnAllowance() {
        #expect(usage(used: 100, included: nil, billed: 5).level(now: month.start + day) == .critical)
    }

    @Test func noAllowanceAndNoBillIsOK() {
        let quota = usage(used: 9000, included: nil)
        #expect(quota.level(now: month.end - day) == .ok)
        #expect(quota.fraction == nil)
        #expect(quota.amount == "9,000 min")
        #expect(quota.badge == "9,000 min")
    }

    @Test func aPaceThatRunsOutBeforeTheResetWatches() {
        // Half the allowance in a third of the month is on pace for 150%.
        let now = month.start + month.duration / 3
        let quota = usage(used: 1000)
        #expect(quota.projected(now: now).map { ($0 - 3000).magnitude < 1 } == true)
        #expect(quota.level(now: now) == .watch)
        #expect(quota.detail(now: now).contains("on pace for 3,000"))
    }

    @Test func thePaceWaitsForTheFirstDaysOfThePeriod() {
        let early = month.start + 2 * day
        let quota = usage(used: 400)
        #expect(quota.projected(now: early) == nil)
        #expect(quota.level(now: early) == .ok)
        #expect(quota.projected(now: month.start + 3 * day) != nil)
    }

    @Test func theAmountShowsUsedOfIncluded() {
        let quota = usage(used: 1240)
        #expect(quota.amount == "1,240 of 2,000 min (62%)")
        #expect(quota.badge == "62%")
    }

    @Test func theDetailNamesTheBilledMinutes() {
        let quota = usage(used: 2100, billed: 100)
        #expect(quota.detail(now: month.start + 20 * day).contains("100 min billed"))
    }

    @Test func theWorstUsageWinsByLevelThenFraction() {
        let now = month.start + 30 * day
        let low = usage(used: 100)
        let high = QuotaUsage(
            provider: .xcodeCloud, account: "Plan", used: 20, included: 25, periodStart: month.start,
            resetsAt: month.end)
        let board = QuotaBoard(readings: [
            QuotaReading(usage: low), QuotaReading(usage: high),
            QuotaReading(provider: .githubActions, account: "other", problem: "refused"),
        ])
        #expect(board.worst(now: now) == high)
        #expect(board.level(now: now) == .watch)
        #expect(board.hasProblem)
    }

    @Test func replacingAProviderKeepsTheOthers() {
        var board = QuotaBoard()
        board.replace(.xcodeCloud, with: [QuotaReading(provider: .xcodeCloud, account: "Plan", problem: "x")])
        board.replace(.githubActions, with: [QuotaReading(usage: usage(used: 1))])
        board.replace(.githubActions, with: [QuotaReading(usage: usage(used: 2))])
        #expect(board.readings.count == 2)
        #expect(board.usages.map(\.used) == [2])
        board.remove(.xcodeCloud)
        #expect(board.readings.count == 1)
    }

    @Test func includedMinutesParseADefaultAndOverrides() {
        let parsed = IncludedMinutes.parse("3000, Acme=50_000; solo=0")
        #expect(parsed.fallback == 3000)
        #expect(parsed.override(for: "acme") == 50000)
        #expect(parsed.override(for: "SOLO") == 0)
        #expect(parsed.override(for: "someone") == nil)
        #expect(IncludedMinutes.parse("").fallback == nil)
    }

    @Test func theAllowanceComesFromTheOverrideThenThePlanThenTheBill() {
        let setting = IncludedMinutes.parse("4000, acme=7000, solo=0")
        func allowance(_ account: String, plan: String? = nil, billed: Double = 0, covered: Double = 0) -> Double? {
            GitHubActionsQuota.allowance(
                account: account, setting: setting, plan: plan, billed: billed, covered: covered)
        }
        #expect(allowance("acme", plan: "enterprise") == 7000)
        #expect(allowance("solo", plan: "team") == nil)
        #expect(allowance("other", plan: "enterprise", billed: 10, covered: 900) == 50000)
        #expect(allowance("other", plan: "Team") == 3000)
        #expect(allowance("other", billed: 10, covered: 900) == 900)
        #expect(allowance("other") == 4000)
        let blank = GitHubActionsQuota.allowance(
            account: "x", setting: IncludedMinutes(), plan: nil, billed: 0, covered: 0)
        #expect(blank == 2000)
    }

    @Test func extremeValuesShowADashInsteadOfACrash() {
        let huge = usage(used: 1e300, included: 1e-300)
        #expect(huge.amount.contains("–"))
        #expect(huge.badge == "–%")
        #expect(QuotaUsage.minutes(.nan) == "–")
        #expect(QuotaUsage.minutes(.infinity) == "–")
    }

    @Test func includedMinutesIgnoreValuesOutOfRange() {
        let parsed = IncludedMinutes.parse("1e100, acme=1e-300, big=1e100, neg=-5, ok=2500.4")
        #expect(parsed.fallback == nil)
        #expect(parsed.override(for: "acme") == 0)
        #expect(parsed.override(for: "big") == nil)
        #expect(parsed.override(for: "neg") == nil)
        #expect(parsed.override(for: "ok") == 2500)
    }

    @Test func theSampleShowsTheWatchLevelOnAnyDay() {
        for offset in stride(from: 0.0, through: 31, by: 1) {
            let now = month.start + offset * day
            let board = QuotaBoard.sample(now: now)
            #expect(board.level(now: now) == .watch)
            #expect(board.worst(now: now)?.badge == "40%")
            #expect(board.hasProblem)
        }
    }

    @Test func theResetDayIsTheUTCDay() {
        #expect(usage(used: 1).detail(now: month.start + day).hasSuffix("resets Jan 1"))
    }

    @Test func theActionsSummarySumsMinuteSKUs() throws {
        let json = """
            {"timePeriod":{"year":2026,"month":12},"user":"acme","usageItems":[
              {"product":"actions","sku":"actions_linux","unitType":"Minutes","pricePerUnit":0.008,
               "grossQuantity":1200,"grossAmount":9.6,"discountQuantity":1200,"discountAmount":9.6,
               "netQuantity":0,"netAmount":0},
              {"product":"actions","sku":"actions_macos","unitType":"Minutes","pricePerUnit":0.08,
               "grossQuantity":40,"grossAmount":3.2,"discountQuantity":30,"discountAmount":2.4,
               "netQuantity":10,"netAmount":0.8},
              {"product":"actions","sku":"actions_storage","unitType":"GigabyteHours","pricePerUnit":0.0003,
               "grossQuantity":500,"grossAmount":0.15,"discountQuantity":500,"discountAmount":0.15,
               "netQuantity":0,"netAmount":0}
            ]}
            """
        let reply = try JSONDecoder().decode(GitHubActionsQuota.SummaryReply.self, from: Data(json.utf8))
        let now = month.start + 10 * day
        let quota = GitHubActionsQuota.usage(
            from: reply, account: "acme", included: IncludedMinutes(), plan: "team", now: now)
        #expect(quota.used == 1240)
        #expect(quota.billed == 10)
        #expect(quota.included == 3000)
        #expect(quota.periodStart == month.start)
        #expect(quota.resetsAt == month.end)
        #expect(quota.level(now: now) == .critical)
    }

    @Test func aRefusedUserReportNamesTheScope() {
        let user = GitHubActionsQuota.problem(for: GitHubError.http(status: 404, body: ""), isUser: true)
        #expect(user.contains("gh auth refresh -s user"))
        let org = GitHubActionsQuota.problem(for: GitHubError.http(status: 403, body: ""), isUser: false)
        #expect(org.contains("billing manager"))
    }

    @Test func theSummaryAsksForTheUTCMonth() {
        // 2026-12-31 23:30 UTC is still December in UTC.
        let query = GitHubActionsQuota.summaryQuery(now: Date(timeIntervalSince1970: 1_798_759_800))
        #expect(query.map(\.name) == ["product", "year", "month"])
        #expect(query.map(\.value) == ["actions", "2026", "12"])
    }

    @Test func theBillingMonthIsUTC() {
        let interval = GitHubActionsQuota.month(containing: Date(timeIntervalSince1970: 1_796_860_800))
        #expect(interval.start == Date(timeIntervalSince1970: 1_796_083_200))  // 2026-12-01 00:00 UTC
        #expect(interval.duration == 31 * 24 * 3600)
    }
}
