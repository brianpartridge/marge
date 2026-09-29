import AppKit
import MargeCore
import SwiftUI

/// One pull request in the pop-down list.
struct PullRequestRow: View {
    let pr: PullRequest
    let phase: Phase
    /// Claude desktop sessions that worked on this pull request, most relevant first.
    let sessions: [ClaudeSession]
    /// How many members of the stack are ready. Nil outside a stack.
    let stackReadiness: StackReadiness?
    /// The lowest unready pull request below this one in its stack. The row is muted when set.
    let stackBlocker: PullRequestID?
    let isReviewed: Bool
    let onMarkReviewed: () -> Void
    let onClearReviewed: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            stackIndent
            VStack(alignment: .leading, spacing: 3) {
                titleLine
                statusLine
                if sessions.first != nil || !pr.issues.isEmpty {
                    LinksLine(session: sessions.first, otherSessions: max(sessions.count - 1, 0), issues: pr.issues)
                }
            }
            Spacer(minLength: 0)
            if phase != .draft {
                Image(systemName: phase.symbolName)
                    .foregroundStyle(phase.tint)
                    .tooltip("Phase: \(phase.title)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .opacity(stackBlocker == nil ? 1 : 0.4)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .contextMenu {
            Button("Open on GitHub", action: open)
            Button("Copy URL") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(pr.url.absoluteString, forType: .string)
            }
            if !sessions.isEmpty {
                Divider()
                ForEach(sessions) { session in
                    Button("Open in Claude: \(session.title)") {
                        NSWorkspace.shared.open(session.link)
                    }
                }
            }
            Divider()
            if isReviewed {
                Button("Clear Self-Review Mark", action: onClearReviewed)
            } else {
                Button("Mark as Self-Reviewed", action: onMarkReviewed)
            }
        }
    }

    @ViewBuilder
    private var stackIndent: some View {
        if let stack = pr.stack {
            HStack(spacing: 0) {
                Color.clear.frame(width: CGFloat(stack.position - 1) * 10)
                Image(systemName: stack.kind == .official ? "square.stack.3d.up.fill" : "square.stack.3d.up")
                    .foregroundStyle(stackReadiness?.isComplete == true ? Color.green : Color.secondary)
                    .tooltip(stackHelp(stack))
            }
        }
    }

    private func stackHelp(_ stack: StackInfo) -> String {
        let kind = stack.kind == .official ? "Official" : "Unofficial"
        var text = "\(kind) stack, position \(stack.position) of \(stack.size)"
        if let blocker = stackBlocker {
            text += "\nWaits on \(blocker) below it"
        }
        if let readiness = stackReadiness {
            text +=
                readiness.isComplete
                ? "\nEvery member is ready" : "\n\(readiness.ready) of \(readiness.total) members ready"
        }
        return text
    }

    private var titleLine: some View {
        HStack(spacing: 6) {
            Text(pr.title)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private var statusLine: some View {
        HStack(spacing: 10) {
            Text(pr.id.description)
                .foregroundStyle(.secondary)
                .tooltip(branchHelp)
            StatusBadge(
                symbol: pr.isDraft ? "pencil" : "doc.text.magnifyingglass",
                tint: pr.isDraft ? .secondary : .green,
                help: pr.isDraft ? "Draft pull request" : "Ready for review, not a draft"
            )
            StatusBadge(symbol: pr.copilot.state.symbolName, tint: pr.copilot.state.tint, help: copilotHelp)
            StatusBadge(symbol: pr.reviewDecision.symbolName, tint: pr.reviewDecision.tint, help: reviewHelp)
            StatusBadge(symbol: pr.checks.state.symbolName, tint: checksTint, help: checksHelp)
            if pr.autoMergeEnabled {
                StatusBadge(symbol: "bolt.fill", tint: .purple, help: "Auto-merge enabled")
            }
            if pr.mergeability == .conflicting {
                StatusBadge(symbol: "arrow.triangle.branch", tint: .red, help: "Merge conflicts")
            }
            if pr.unresolvedThreads > 0 {
                StatusBadge(symbol: "bubble.left", tint: .orange, help: "\(pr.unresolvedThreads) unresolved threads")
            }
        }
        .font(.caption)
    }

    private var branchHelp: String {
        var text = "\(pr.headRef) into \(pr.baseRef)"
        if pr.isAgentAuthored {
            text += "\nAgent-authored: a commit email contains the agent marker"
        }
        return text
    }

    private var copilotHelp: String {
        var text = "Copilot: \(pr.copilot.state.title)"
        if let findings = pr.copilot.findings {
            text += ", \(findings) findings"
        }
        if pr.copilot.unresolvedThreads > 0 {
            text += ", \(pr.copilot.unresolvedThreads) open comments"
        }
        if pr.copilot.isStale {
            text += " (reviewed an older commit)"
        }
        return text
    }

    private var reviewHelp: String {
        var lines = ["Reviews: \(pr.reviewDecision.title)"]
        for reviewer in pr.reviewers {
            lines.append("\(reviewer.login): \(reviewer.state.rawValue)\(reviewer.isStale ? " (stale)" : "")")
        }
        return lines.joined(separator: "\n")
    }

    private var checksTint: Color {
        if pr.checks.state == .failed, !pr.checks.blocksMerge {
            return .orange
        }
        return pr.checks.state.tint
    }

    private var checksHelp: String {
        let checks = pr.checks
        var text = "Checks: \(checks.state.rawValue), \(checks.passed)/\(checks.total) passed"
        if checks.failed > 0 {
            text += ", failed: \(checks.failedNames.joined(separator: ", "))"
            if !checks.blocksMerge {
                text += " (optional)"
            }
        }
        return text
    }

    private func open() {
        NSWorkspace.shared.open(pr.url)
    }
}

/// The third line of a row: links out of Marge. The Claude session that worked on
/// the pull request, and the tickets or issues named in its title.
struct LinksLine: View {
    let session: ClaudeSession?
    /// How many more sessions match. They are in the context menu.
    let otherSessions: Int
    let issues: [IssueReference]

    var body: some View {
        HStack(spacing: 12) {
            if let session {
                OutboundLink(
                    title: session.title,
                    url: session.link,
                    suffix: otherSessions > 0 ? "+\(otherSessions)" : nil,
                    help: otherSessions > 0
                        ? "Open in Claude. \(otherSessions) more in the context menu." : "Open in Claude"
                )
            }
            ForEach(issues) { issue in
                OutboundLink(title: issue.key, url: issue.url, suffix: nil, help: "Open \(issue.url.host() ?? "issue")")
            }
        }
        .font(.caption)
    }
}

/// A grey link with an arrow that opens a URL. Underlines and darkens on hover.
struct OutboundLink: View {
    let title: String
    let url: URL
    let suffix: String?
    let help: String

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .lineLimit(1)
                .truncationMode(.tail)
                .underline(hovering)
            Image(systemName: "arrow.up.forward")
                .font(.caption2.weight(.semibold))
            if let suffix {
                Text(suffix)
                    .foregroundStyle(.tertiary)
            }
        }
        .foregroundStyle(hovering ? Color.primary : Color.secondary)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            NSWorkspace.shared.open(url)
        }
        .tooltip(help)
    }
}

/// A single status glyph with a tooltip.
struct StatusBadge: View {
    let symbol: String
    let tint: Color
    let help: String

    var body: some View {
        Image(systemName: symbol)
            .foregroundStyle(tint)
            .tooltip(help)
    }
}
