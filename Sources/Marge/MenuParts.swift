import MargeCore
import SwiftUI

/// A label that starts a group of rows.
struct SectionHeader: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(title.uppercased())
            Text(String(count))
                .foregroundStyle(.tertiary)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(.quaternary.opacity(0.35))
    }
}

/// Compact section counts shown in the header. Matches the menu bar item.
struct RollupSummary: View {
    let rollup: Rollup

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ListSection.allCases, id: \.self, content: count)
        }
        .font(.caption)
    }

    @ViewBuilder
    private func count(_ section: ListSection) -> some View {
        let value = rollup.count(section)
        if value > 0 {
            HStack(spacing: 3) {
                GlyphImage(glyph: section.glyph)
                Text(String(value))
            }
            .foregroundStyle(section.tint)
            .tooltip("\(value) \(section.title.lowercased())")
        }
    }
}

/// Shown while loading and when there are no open pull requests.
struct EmptyState: View {
    let isLoading: Bool
    let interval: Duration

    var body: some View {
        VStack(spacing: 8) {
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                Text("Loading pull requests…")
                    .foregroundStyle(.secondary)
            } else {
                GlyphImage(glyph: .octicon("check-circle-24"), size: 28)
                    .foregroundStyle(.secondary)
                Text("No open pull requests")
                    .font(.headline)
                Text("Marge checks GitHub every \(Int(interval.components.seconds)) seconds.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
}
