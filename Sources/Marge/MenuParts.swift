import MargeCore
import SwiftUI

/// A label that starts a group of rows. A click collapses or opens the group.
struct SectionHeader: View {
    let title: String
    let count: Int
    /// Repository names keep their case. Other titles show in capitals.
    var keepsCase = false
    let isCollapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    .frame(width: 8)
                Text(keepsCase ? title : title.uppercased())
                    .lineLimit(1)
                    .truncationMode(.middle)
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip(isCollapsed ? "Show these rows" : "Hide these rows")
        .accessibilityValue(isCollapsed ? "collapsed" : "expanded")
    }
}

/// The control in the header that sets how the list groups its rows.
struct GroupingPicker: View {
    let grouping: ListGrouping
    let onChange: (ListGrouping) -> Void

    var body: some View {
        Picker("Group by", selection: Binding(get: { grouping }, set: { onChange($0) })) {
            ForEach(ListGrouping.allCases, id: \.self) { grouping in
                Text(grouping.title).tag(grouping)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .tooltip("Group the pull requests by status or by repository")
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
