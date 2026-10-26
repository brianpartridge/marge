import Foundation
import Testing

@testable import MargeCore

@Suite("PollingBackoff")
struct PollingBackoffTests {
    private func limit(_ remaining: Int, resetIn: TimeInterval = 1800) -> RateLimit {
        RateLimit(cost: 1, remaining: remaining, limit: 5000, resetAt: Date(timeIntervalSince1970: 1_000_000 + resetIn))
    }

    private let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func healthyBudgetKeepsTheConfiguredInterval() {
        #expect(PollingBackoff.interval(configured: 60, rateLimit: limit(4000), now: now) == 60)
        #expect(PollingBackoff.interval(configured: 60, rateLimit: nil, now: now) == 60)
        #expect(!PollingBackoff.isSlowed(limit(4000)))
    }

    @Test func lowBudgetSlowsToFiveMinutes() {
        #expect(PollingBackoff.interval(configured: 60, rateLimit: limit(499), now: now) == 300)
        #expect(PollingBackoff.interval(configured: 600, rateLimit: limit(499), now: now) == 600)
        #expect(PollingBackoff.isSlowed(limit(499)))
    }

    @Test func nearlyEmptyBudgetWaitsForReset() {
        #expect(PollingBackoff.interval(configured: 60, rateLimit: limit(99, resetIn: 1800), now: now) == 1805)
        #expect(PollingBackoff.interval(configured: 60, rateLimit: limit(99, resetIn: -10), now: now) == 60)
        #expect(PollingBackoff.shouldSkipExtraRefresh(limit(99)))
        #expect(!PollingBackoff.shouldSkipExtraRefresh(limit(100)))
    }

    @Test func budgetLevelFollowsTheThresholds() {
        #expect(PollingBackoff.level(nil) == .normal)
        #expect(PollingBackoff.level(limit(4000)) == .normal)
        #expect(PollingBackoff.level(limit(500)) == .normal)
        #expect(PollingBackoff.level(limit(499)) == .low)
        #expect(PollingBackoff.level(limit(100)) == .low)
        #expect(PollingBackoff.level(limit(99)) == .exhausted)
        #expect(PollingBackoff.level(limit(0)) == .exhausted)
    }
}
