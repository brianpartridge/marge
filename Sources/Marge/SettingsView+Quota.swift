import SwiftUI

/// The CI quota sections of the GitHub pane, kept apart so the pane file stays short.
extension GitHubPane {
    var actionsQuotaSection: some View {
        Section("Actions quota") {
            Toggle("Show the GitHub Actions minutes in the footer", isOn: $actionsQuotaEnabled)
                .onChange(of: actionsQuotaEnabled) {
                    model.startQuotaPolling()
                }
            // Its own debounce restarts only the quota poll. A source rebuild would also restart the
            // fleet poll and reset its health clocks, and the shared debounce would cancel other fields.
            settingField(
                "Included minutes, such as 3000, acme=50000", text: $actionsIncludedMinutes,
                debounce: $pendingQuotaApply
            ) {
                model.startQuotaPolling()
            }
            Text("\(Self.actionsQuotaCaption) \(model.quotaStatus).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    static let actionsQuotaCaption = [
        "Marge reads this month's Actions minutes of each account that owns a pull request repository,",
        "from GitHub's billing report, every 15 minutes. Your own account needs the `user` scope:",
        "run `gh auth refresh -s user`, or give the runners token the Plan permission.",
        "An organization needs an owner or a billing manager.",
        "GitHub does not report the included minutes. Marge takes them from this field's override for",
        "the account, then the account's plan, then the minutes GitHub covered once it bills more,",
        "then this field's default, then 2,000 for GitHub Free. Use 0 for no allowance.",
        "The footer turns orange at 75% or on pace to run out, and red at 90% or when minutes are billed.",
    ].joined(separator: " ")
}
