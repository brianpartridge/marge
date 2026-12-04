import MargeCore
import SwiftUI

/// The footer's quota line: a gauge and the allowance nearest its end, such as `Actions 62%`.
/// Its tooltip lists every account of every provider, with the problems.
struct QuotaSummary: View {
    let quotas: QuotaBoard
    let status: String

    var body: some View {
        let now = Date.now
        HStack(spacing: 4) {
            GlyphImage(glyph: QuotaStyle.glyph)
            if let worst = quotas.worst(now: now) {
                Text("\(worst.provider.shortTitle) \(worst.badge)")
            } else if quotas.hasProblem {
                GlyphImage(glyph: .octicon("alert-16"))
            }
        }
        .foregroundStyle(QuotaStyle.tint(quotas.level(now: now)))
        .tooltip(help(now: now))
    }

    private func help(now: Date) -> String {
        var lines = ["CI quotas"]
        lines += quotas.readings.map { $0.line(now: now) }
        lines.append(status)
        return lines.joined(separator: "\n")
    }
}

enum QuotaStyle {
    static let glyph = Glyph.symbol("gauge.with.dots.needle.67percent")

    static func tint(_ level: QuotaLevel) -> Color {
        switch level {
        case .ok: .secondary
        case .watch: .orange
        case .critical: .red
        }
    }
}
