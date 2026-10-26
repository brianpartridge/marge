import Foundation

/// Slows polling when the GitHub rate limit runs low.
public enum PollingBackoff {
    /// Under this many points, polls wait at least `slowInterval`.
    public static let slowThreshold = 500
    /// Under this many points, polls wait for the limit to reset.
    public static let stopThreshold = 100
    public static let slowInterval: TimeInterval = 300

    /// Seconds to wait before the next poll.
    public static func interval(configured: TimeInterval, rateLimit: RateLimit?, now: Date = .now) -> TimeInterval {
        guard let rateLimit else { return configured }
        if rateLimit.remaining < stopThreshold {
            return max(configured, rateLimit.resetAt.timeIntervalSince(now) + 5)
        }
        if rateLimit.remaining < slowThreshold {
            return max(configured, slowInterval)
        }
        return configured
    }

    /// True when polling is slower than configured because the budget is low.
    public static func isSlowed(_ rateLimit: RateLimit?) -> Bool {
        guard let rateLimit else { return false }
        return rateLimit.remaining < slowThreshold
    }

    /// True when an extra refresh, such as one from the notifications feed, should wait.
    public static func shouldSkipExtraRefresh(_ rateLimit: RateLimit?) -> Bool {
        guard let rateLimit else { return false }
        return rateLimit.remaining < stopThreshold
    }

    /// How much of the budget is left, for the refresh indicator's tint.
    public enum BudgetLevel: Sendable {
        /// Enough points. Polling runs at the configured interval.
        case normal
        /// Under `slowThreshold`. Polling is slowed.
        case low
        /// Under `stopThreshold`. Polling waits for the reset.
        case exhausted
    }

    /// The budget level for `rateLimit`. Unknown budgets count as normal.
    public static func level(_ rateLimit: RateLimit?) -> BudgetLevel {
        guard let rateLimit else { return .normal }
        if rateLimit.remaining < stopThreshold { return .exhausted }
        if rateLimit.remaining < slowThreshold { return .low }
        return .normal
    }
}
