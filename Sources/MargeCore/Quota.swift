import Foundation

/// A metered CI allowance: the minutes one account used of the minutes its plan includes
/// in one billing period. GitHub Actions and Xcode Cloud both report this shape.
public struct QuotaUsage: Sendable, Equatable {
    public enum Provider: String, Sendable, CaseIterable {
        case githubActions
        case xcodeCloud

        public var title: String {
            switch self {
            case .githubActions: "GitHub Actions"
            case .xcodeCloud: "Xcode Cloud"
            }
        }

        /// A short name for the footer.
        public var shortTitle: String {
            switch self {
            case .githubActions: "Actions"
            case .xcodeCloud: "Xcode Cloud"
            }
        }
    }

    public let provider: Provider
    /// The account that pays: a GitHub user or organization, or an Xcode Cloud plan.
    public let account: String
    /// Minutes used in this period.
    public let used: Double
    /// Minutes the plan includes in this period. Nil when the provider does not say and no setting gives it.
    public let included: Double?
    /// Minutes past the allowance that cost money.
    public let billed: Double
    public let periodStart: Date
    public let resetsAt: Date

    public init(
        provider: Provider, account: String, used: Double, included: Double?, billed: Double = 0,
        periodStart: Date, resetsAt: Date
    ) {
        self.provider = provider
        self.account = account
        self.used = used
        self.included = included
        self.billed = billed
        self.periodStart = periodStart
        self.resetsAt = resetsAt
    }

    /// The part of the allowance used, such as 0.62. Nil without an allowance.
    public var fraction: Double? {
        guard let included, included > 0 else { return nil }
        return used / included
    }

    /// Minutes used at reset if the pace so far holds. Nil before `QuotaRules.minimumElapsed`
    /// of the period, because a few early builds give a wild pace.
    public func projected(now: Date) -> Double? {
        let length = resetsAt.timeIntervalSince(periodStart)
        let elapsed = now.timeIntervalSince(periodStart)
        guard length > 0, elapsed >= QuotaRules.minimumElapsed, elapsed < length else { return nil }
        return used * length / elapsed
    }

    /// The headroom rule. See `QuotaLevel`.
    public func level(now: Date) -> QuotaLevel {
        if billed > 0 {
            return .critical
        }
        guard let fraction, let included else { return .ok }
        if fraction >= QuotaRules.criticalFraction {
            return .critical
        }
        if fraction >= QuotaRules.watchFraction {
            return .watch
        }
        if let projected = projected(now: now), projected >= included {
            return .watch
        }
        return .ok
    }

    /// `1,240 of 2,000 min (62%)`, or `1,240 min` without an allowance.
    public var amount: String {
        let usedText = Self.minutes(used)
        guard let included, let fraction else { return "\(usedText) min" }
        return "\(usedText) of \(Self.minutes(included)) min (\(Self.percent(fraction)))"
    }

    /// The tooltip line: the amount, the billed overage, the pace, and the reset day.
    public func detail(now: Date) -> String {
        var parts = [amount]
        if billed > 0 {
            parts.append("\(Self.minutes(billed)) min billed")
        } else if let projected = projected(now: now), let included, projected >= included {
            parts.append("on pace for \(Self.minutes(projected))")
        }
        parts.append("resets \(Self.day(resetsAt))")
        return parts.joined(separator: ", ")
    }

    /// `62%`, or the minutes used without an allowance. Shown in the footer.
    public var badge: String {
        fraction.map(Self.percent) ?? "\(Self.minutes(used)) min"
    }

    /// `Jan 1`. Billing periods turn at midnight UTC, so the day is the UTC day.
    static func day(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.timeZone = TimeZone(identifier: "UTC")!
        return date.formatted(style)
    }

    /// A whole number of minutes. A value past `Int`'s range, or not finite, shows as a dash.
    static func minutes(_ value: Double) -> String {
        guard let whole = Int(exactly: value.rounded()) else { return "–" }
        return whole.formatted(.number.grouping(.automatic))
    }

    static func percent(_ fraction: Double) -> String {
        guard let whole = Int(exactly: (fraction * 100).rounded(.down)) else { return "–%" }
        return "\(whole)%"
    }
}

/// How close an allowance is to its end.
public enum QuotaLevel: Int, Sendable, Comparable {
    /// Under `QuotaRules.watchFraction`, and not on pace to run out.
    case ok
    /// At or past `QuotaRules.watchFraction`, or on pace to use it all before the reset.
    case watch
    /// At or past `QuotaRules.criticalFraction`, or minutes are billed past the allowance.
    case critical

    public static func < (lhs: QuotaLevel, rhs: QuotaLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

public enum QuotaRules {
    public static let watchFraction = 0.75
    public static let criticalFraction = 0.9
    /// The pace counts only after this much of the period.
    public static let minimumElapsed: TimeInterval = 3 * 24 * 3600
}

/// One account's reading from one provider: its usage, or why there is none.
public struct QuotaReading: Sendable, Equatable {
    public let provider: QuotaUsage.Provider
    public let account: String
    public let usage: QuotaUsage?
    /// Why the usage is missing, with a hint to fix it.
    public let problem: String?

    public init(usage: QuotaUsage) {
        self.provider = usage.provider
        self.account = usage.account
        self.usage = usage
        self.problem = nil
    }

    public init(provider: QuotaUsage.Provider, account: String, problem: String) {
        self.provider = provider
        self.account = account
        self.usage = nil
        self.problem = problem
    }

    /// `GitHub Actions · acme: 1,240 of 2,000 min (62%), resets Jan 1`.
    public func line(now: Date) -> String {
        let text = usage?.detail(now: now) ?? problem ?? "no reading"
        return "\(provider.title) · \(account): \(text)"
    }
}

/// The readings of every provider. Each provider polls on its own and replaces only its own readings.
public struct QuotaBoard: Sendable, Equatable {
    public private(set) var readings: [QuotaReading] = []

    public init(readings: [QuotaReading] = []) {
        self.readings = readings
    }

    public mutating func replace(_ provider: QuotaUsage.Provider, with readings: [QuotaReading]) {
        self.readings = self.readings.filter { $0.provider != provider } + readings
        self.readings.sort { ($0.provider.rawValue, $0.account) < ($1.provider.rawValue, $1.account) }
    }

    public mutating func remove(_ provider: QuotaUsage.Provider) {
        readings.removeAll { $0.provider == provider }
    }

    public var isEmpty: Bool { readings.isEmpty }

    public var usages: [QuotaUsage] { readings.compactMap(\.usage) }

    /// The usage nearest its end: the highest level, then the highest fraction.
    public func worst(now: Date) -> QuotaUsage? {
        usages.max { lhs, rhs in
            (lhs.level(now: now), lhs.fraction ?? 0) < (rhs.level(now: now), rhs.fraction ?? 0)
        }
    }

    public func level(now: Date) -> QuotaLevel {
        worst(now: now)?.level(now: now) ?? .ok
    }

    /// True when a reading failed. The footer shows it.
    public var hasProblem: Bool { readings.contains { $0.problem != nil } }
}

/// The included minutes setting: a default, then overrides per account, such as `3000, acme=50000`.
public struct IncludedMinutes: Sendable, Equatable {
    /// GitHub Free includes 2,000 minutes a month.
    public static let githubFreeDefault = 2000.0

    /// The bare number of the setting. Nil when the setting has none.
    public var fallback: Double?
    public var byAccount: [String: Double]

    public init(fallback: Double? = nil, byAccount: [String: Double] = [:]) {
        self.fallback = fallback
        self.byAccount = byAccount
    }

    /// Reads `3000, acme=50000`. Account names ignore case. `0` means no allowance.
    public static func parse(_ text: String) -> IncludedMinutes {
        var result = IncludedMinutes()
        for part in text.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isNewline }) {
            let item = part.trimmingCharacters(in: .whitespaces)
            if let equals = item.firstIndex(of: "=") {
                let account = item[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
                let value = item[item.index(after: equals)...].trimmingCharacters(in: .whitespaces)
                if !account.isEmpty, let minutes = Self.number(value) {
                    result.byAccount[account] = minutes
                }
            } else if let minutes = Self.number(item) {
                result.fallback = minutes
            }
        }
        return result
    }

    /// The account's override, where `0` is a real value.
    public func override(for account: String) -> Double? {
        byAccount[account.lowercased()]
    }

    /// The largest allowance the field accepts: more than any GitHub plan includes.
    public static let maximum = 10_000_000.0

    /// A whole number from 0 to `maximum`. Anything else is ignored.
    private static func number(_ text: String) -> Double? {
        guard let value = Double(text.replacingOccurrences(of: "_", with: "")),
            value.isFinite, value >= 0, value <= maximum
        else { return nil }
        return value.rounded()
    }
}

extension QuotaBoard {
    /// Sample quotas: one account on pace to run out, one refused, and an Xcode Cloud plan.
    public static var sample: QuotaBoard {
        let now = Date.now
        let month = GitHubActionsQuota.month(containing: now)
        let elapsed = max(now.timeIntervalSince(month.start), QuotaRules.minimumElapsed)
        let length = month.duration
        // On pace for 110% of the allowance at reset, so the sample shows the watch level.
        let used = (2000 * 1.1 * elapsed / length).rounded()
        return QuotaBoard(readings: [
            QuotaReading(
                usage: QuotaUsage(
                    provider: .githubActions, account: "acme", used: used, included: 2000,
                    periodStart: month.start, resetsAt: month.end)),
            QuotaReading(
                usage: QuotaUsage(
                    provider: .xcodeCloud, account: "Xcode Cloud 25 Hours", used: 240, included: 1500,
                    periodStart: month.start, resetsAt: month.end)),
            QuotaReading(
                provider: .githubActions, account: "octocat",
                problem: GitHubActionsQuota.problem(for: GitHubError.http(status: 404, body: ""), isUser: true)),
        ])
    }
}
