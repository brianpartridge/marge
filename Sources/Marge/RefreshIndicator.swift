import MargeCore
import SwiftUI

/// The footer's refresh glyph. It spins while a refresh runs and takes the budget's tint.
///
/// The last refresh time and the API budget live in its tooltip.
struct RefreshIndicator: View {
    let isRefreshing: Bool
    let lastRefresh: Date?
    let rateLimit: RateLimit?
    let nextPollInterval: TimeInterval
    let refresh: () -> Void

    var body: some View {
        Button(action: refresh) {
            glyph
                .frame(width: 16, height: 16)
                .foregroundStyle(level.tint)
        }
        .buttonStyle(.borderless)
        .disabled(isRefreshing)
        .tooltip(help)
    }

    @ViewBuilder
    private var glyph: some View {
        if isRefreshing {
            TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
                GlyphImage(glyph: .octicon("sync-16"))
                    .rotationEffect(.degrees(turn * 360))
            }
        } else {
            GlyphImage(glyph: .octicon("sync-16"))
        }
    }

    private var level: PollingBackoff.BudgetLevel {
        PollingBackoff.level(rateLimit)
    }

    private var help: String {
        var lines = [isRefreshing ? "Refreshing…" : updatedLine]
        if let rateLimit {
            let reset = Self.relative.localizedString(for: rateLimit.resetAt, relativeTo: .now)
            lines.append("GitHub API: \(rateLimit.remaining) of \(rateLimit.limit) points left, resets \(reset)")
        }
        switch level {
        case .normal:
            break
        case .low:
            lines.append("Polling every \(Durations.short(nextPollInterval)) until the budget recovers")
        case .exhausted:
            lines.append("Polling waits \(Durations.short(nextPollInterval)) for the budget to reset")
        }
        if !isRefreshing {
            lines.append("Click to refresh now")
        }
        return lines.joined(separator: "\n")
    }

    private var updatedLine: String {
        guard let lastRefresh else { return "Not updated yet" }
        if Date.now.timeIntervalSince(lastRefresh) < 60 { return "Updated just now" }
        return "Updated \(Self.relative.localizedString(for: lastRefresh, relativeTo: .now))"
    }

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}
