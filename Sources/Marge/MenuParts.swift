import MargeCore
import SwiftUI

/// A label that starts a group of rows. A click collapses or opens the group.
///
/// A header with `openURLs` shows an "Open All" button while the pointer is over it.
struct SectionHeader: View {
    let title: String
    let count: Int
    /// Repository names keep their case. Other titles show in capitals.
    var keepsCase = false
    let isCollapsed: Bool
    /// What "Open All" opens, in order. Empty for a header without the button.
    var openURLs: [URL] = []
    let onToggle: () -> Void

    @State private var hovering = false

    var body: some View {
        toggle
            .overlay(alignment: .trailing) {
                if !openURLs.isEmpty {
                    OpenAllButton(urls: openURLs, isHeaderHovered: hovering)
                        .padding(.trailing, 12 - OpenAllButton.inset)
                        // The header's label sits 2 points below its center.
                        .offset(y: 2)
                }
            }
            .onHover { hovering = $0 }
    }

    private var toggle: some View {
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
                if !openURLs.isEmpty {
                    // Keeps a long title clear of the button, so the title does not move on hover.
                    Spacer(minLength: OpenAllButton.inset)
                    Text(OpenAllButton.title)
                        .fixedSize()
                        .hidden()
                }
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

/// Opens every pull request of a group. It shows while the pointer is over the group's
/// header, or while it has the keyboard focus.
///
/// A tap gesture, not a `Button`, for the same reason as `CopyButton`.
struct OpenAllButton: View {
    static let title = "Open All"
    /// The space between the text and the edge of the highlight.
    static let inset: CGFloat = 5

    let urls: [URL]
    let isHeaderHovered: Bool

    @State private var hovering = false
    @FocusState private var focused: Bool

    private var help: String { Self.help(count: urls.count) }

    private var isShown: Bool {
        isHeaderHovered || hovering || focused || MenuDebug.forcesTooltip(help)
    }

    var body: some View {
        Text(Self.title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(hovering ? Color.primary : Color.secondary)
            .padding(.horizontal, Self.inset)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.primary.opacity(hovering ? 0.08 : 0))
            )
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture(perform: open)
            .focusable(interactions: .activate)
            .focused($focused)
            .onKeyPress(.space) {
                open()
                return .handled
            }
            .tooltip(help)
            .opacity(isShown ? 1 : 0)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(help)
            .accessibilityAction { open() }
    }

    private func open() {
        for url in urls {
            Links.open(url)
        }
    }

    static func help(count: Int) -> String {
        count == 1 ? "Open 1 pull request in the browser" : "Open all \(count) pull requests in the browser"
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
