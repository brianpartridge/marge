import Foundation

/// Reads the GitHub Actions minutes of each account that owns a watched repository.
///
/// The enhanced billing platform reports usage through
/// `GET /users/{user}/settings/billing/usage/summary` and
/// `GET /organizations/{org}/settings/billing/usage/summary`, for the current month.
/// No billing endpoint gives the plan's included minutes. See `allowance` for where they come from.
/// The user endpoint needs the classic `user` scope, or a fine-grained token with the
/// Plan permission. The organization endpoint needs an owner or a billing manager.
public struct GitHubActionsQuota: Sendable {
    /// Tried in order for each account. The first that GitHub answers wins.
    public let apis: [GitHubAPI]
    public let included: IncludedMinutes

    public init(apis: [GitHubAPI], included: IncludedMinutes) {
        self.apis = apis
        self.included = included
    }

    public struct SummaryReply: Decodable, Sendable {
        public struct Item: Decodable, Sendable {
            public let product: String
            public let sku: String
            public let unitType: String
            public let grossQuantity: Double
            public let discountQuantity: Double
            public let netQuantity: Double
        }

        public let usageItems: [Item]
    }

    private struct Account: Decodable {
        struct Plan: Decodable {
            let name: String
        }

        let login: String
        /// Only the account itself, or an organization's owners, see the plan.
        let plan: Plan?
    }

    /// The included minutes of each GitHub plan, a month.
    public static func planMinutes(_ plan: String?) -> Double? {
        switch plan?.lowercased() {
        case "free": 2000
        case "pro", "team", "developer": 3000
        case "enterprise", "business_plus": 50000
        default: nil
        }
    }

    /// One reading per account. Each token's own account goes through the user endpoint,
    /// and other owners through the organization endpoint. Each token names its own account,
    /// so a runners token of one user and a `gh` token of another each read their own report.
    public func readings(owners: [String], now: Date = .now) async -> [QuotaReading] {
        var identities: [Account?] = []
        for api in apis {
            identities.append(try? await api.rest(path: "user", as: Account.self))
        }
        var readings: [QuotaReading] = []
        for owner in owners {
            readings.append(await reading(owner: owner, identities: identities, now: now))
        }
        return readings
    }

    private func reading(owner: String, identities: [Account?], now: Date) async -> QuotaReading {
        var lastError: Error?
        var refusedAsUser = false
        for (api, identity) in zip(apis, identities) {
            let isUser = owner.caseInsensitiveCompare(identity?.login ?? "") == .orderedSame
            let path =
                isUser
                ? "users/\(owner)/settings/billing/usage/summary"
                : "organizations/\(owner)/settings/billing/usage/summary"
            do {
                let reply = try await api.rest(
                    path: path, query: Self.summaryQuery(now: now), as: SummaryReply.self)
                let plan = isUser ? identity?.plan?.name : await organizationPlan(owner, api: api)
                return QuotaReading(
                    usage: Self.usage(from: reply, account: owner, included: included, plan: plan, now: now))
            } catch {
                lastError = error
                refusedAsUser = refusedAsUser || isUser
            }
        }
        return QuotaReading(
            provider: .githubActions, account: owner, problem: Self.problem(for: lastError, isUser: refusedAsUser))
    }

    /// Only an organization's owners see its plan.
    private func organizationPlan(_ owner: String, api: GitHubAPI) async -> String? {
        try? await api.rest(path: "orgs/\(owner)", as: Account.self).plan?.name
    }

    /// Sums the Actions minutes of the month. GitHub reports minutes per runner SKU.
    public static func usage(
        from reply: SummaryReply, account: String, included: IncludedMinutes, plan: String?, now: Date
    ) -> QuotaUsage {
        let minutes = reply.usageItems.filter {
            $0.product.lowercased() == "actions" && $0.unitType.lowercased().hasPrefix("minute")
        }
        let period = Self.month(containing: now)
        let billed = minutes.reduce(0) { $0 + $1.netQuantity }
        let covered = minutes.reduce(0) { $0 + $1.discountQuantity }
        return QuotaUsage(
            provider: .githubActions,
            account: account,
            used: minutes.reduce(0) { $0 + $1.grossQuantity },
            included: allowance(account: account, setting: included, plan: plan, billed: billed, covered: covered),
            billed: billed,
            periodStart: period.start,
            resetsAt: period.end
        )
    }

    /// The included minutes, first found: the setting's override for the account, the plan's
    /// minutes, the minutes GitHub covered once it bills more (the whole allowance is spent then),
    /// the setting's default, and GitHub Free's 2,000. Zero means no allowance.
    public static func allowance(
        account: String, setting: IncludedMinutes, plan: String?, billed: Double, covered: Double
    ) -> Double? {
        let minutes =
            setting.override(for: account)
            ?? planMinutes(plan)
            ?? (billed > 0 && covered > 0 ? covered : nil)
            ?? setting.fallback
            ?? IncludedMinutes.githubFreeDefault
        return minutes > 0 ? minutes : nil
    }

    /// The Actions product for the UTC month of `now`. GitHub's documentation says the report
    /// covers the year without a month, so the month is always explicit.
    public static func summaryQuery(now: Date) -> [URLQueryItem] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month], from: now)
        return [
            URLQueryItem(name: "product", value: "actions"),
            URLQueryItem(name: "year", value: String(parts.year ?? 0)),
            URLQueryItem(name: "month", value: String(parts.month ?? 0)),
        ]
    }

    /// GitHub bills by the calendar month in UTC.
    public static func month(containing date: Date) -> DateInterval {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.dateInterval(of: .month, for: date)!
    }

    /// GitHub's refusal, with what to change.
    public static func problem(for error: Error?, isUser: Bool) -> String {
        if case .http(let status, _)? = error as? GitHubError, status == 403 || status == 404 || status == 401 {
            return isUser
                ? "GitHub refused the billing report (HTTP \(status)). Run `gh auth refresh -s user`, "
                    + "or save a runners token with the Plan permission"
                : "GitHub refused the billing report (HTTP \(status)). It needs an organization owner "
                    + "or billing manager"
        }
        return error?.localizedDescription ?? "No GitHub token"
    }
}
