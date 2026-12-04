import MargeCore
import SwiftUI

/// The menu bar item: the Marge glyph, then a glyph and count for each non-empty section,
/// then the CI fleet's runners up of all runners while the fleet is degraded,
/// then the CI quota nearest its end while it is critical.
///
/// With no open pull requests and a healthy fleet only the Marge glyph shows.
struct MenuBarLabel: View {
    let rollup: Rollup
    var fleetHealth: FleetHealth = .healthy
    /// The CI quota nearest its end. It shows only at the critical level.
    var quota: QuotaUsage?

    var body: some View {
        HStack(spacing: 5) {
            GlyphImage(glyph: .octicon("git-merge-16"), size: 15)
            ForEach(ListSection.allCases, id: \.self) { section in
                let count = rollup.count(section)
                if count > 0 {
                    HStack(spacing: 2) {
                        GlyphImage(glyph: section.glyph, size: 14)
                        Text(String(count))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                }
            }
            if fleetHealth.isDegraded {
                HStack(spacing: 2) {
                    GlyphImage(glyph: .octicon("server-16"), size: 14)
                    Text(fleetHealth.badge)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(.red)
            }
            if let quota, quota.level(now: .now) == .critical {
                HStack(spacing: 2) {
                    GlyphImage(glyph: QuotaStyle.glyph)
                        .font(.system(size: 12))
                    Text(quota.badge)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(.red)
            }
        }
    }
}
