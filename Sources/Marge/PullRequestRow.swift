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
                Group {
                    ActionLine(
                        glyph: .octicon("git-branch-16"), label: pr.headRef, help: branchHelp,
                        copyText: pr.headRef, copyHelp: "Copy branch name")
                    pullRequestLine
                    if let session = sessions.first {
                        sessionLine(session)
                    }
                    ForEach(pr.issues) { issue in
                        ActionLine(
                            glyph: .octicon("issue-opened-16"), label: issue.key,
                            help: "Open \(issue.url.host() ?? "issue")", url: issue.url,
                            copyText: issue.key, copyHelp: "Copy \(issue.key)")
                    }
                }
                .font(.caption)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                if phase != .draft {
                    GlyphImage(glyph: phase.glyph, size: 14)
                        .foregroundStyle(phase.tint)
                        .tooltip("Phase: \(phase.title)")
                } else {
                    Color.clear.frame(width: 14, height: 14)
                }
                if let diffStat = pr.diffStat {
                    DiffStatView(stat: diffStat)
                }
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
                Pasteboard.copy(pr.url.absoluteString)
            }
            if !sessions.isEmpty {
                Divider()
                ForEach(sessions) { session in
                    Button("Open in Claude: \(session.title)") {
                        Links.open(session.link)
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

    /// The pull request line: its `owner/repo#number`, then the status glyphs.
    private var pullRequestLine: some View {
        HStack(spacing: 10) {
            ActionLine(
                glyph: .octicon("git-pull-request-16"), label: pr.id.description, help: "Open on GitHub",
                url: pr.url)
            StatusBadge(glyph: pr.mergeIndicator.glyph, tint: pr.mergeIndicator.tint, help: pr.mergeIndicator.help)
            StatusBadge(glyph: pr.copilot.state.glyph, tint: pr.copilot.state.tint, help: copilotHelp)
            StatusBadge(glyph: pr.reviewDecision.glyph, tint: pr.reviewDecision.tint, help: reviewHelp)
            StatusBadge(glyph: pr.checks.state.glyph, tint: checksTint, help: checksHelp)
            if pr.mergeability == .conflicting {
                StatusBadge(glyph: .octicon("git-branch-16"), tint: .red, help: "Merge conflicts")
            }
            if pr.unresolvedThreads > 0 {
                let help = "\(pr.unresolvedThreads) unresolved threads"
                StatusBadge(glyph: .octicon("comment-16"), tint: .orange, help: help)
            }
        }
    }

    /// The Claude session that worked on the pull request. The others are in the context menu.
    private func sessionLine(_ session: ClaudeSession) -> some View {
        let others = sessions.count - 1
        return ActionLine(
            glyph: .octicon("sparkle-fill-16"), label: session.title,
            help: others > 0 ? "Open in Claude. \(others) more in the context menu." : "Open in Claude",
            url: session.link, suffix: others > 0 ? "+\(others)" : nil)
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
        Links.open(pr.url)
    }
}

/// One line under the title: a leading glyph, a label, then a copy button, an
/// arrow when the line opens a URL, and an optional suffix.
///
/// The line highlights while the pointer is over it. A click on the line opens the
/// URL, else copies the text. The copy button always copies. Both copies show the
/// button's check for a moment.
struct ActionLine: View {
    let glyph: Glyph
    let label: String
    let help: String
    var url: URL?
    var copyText: String?
    var copyHelp = "Copy"
    var suffix: String?

    @State private var hovering = false
    @State private var copied = false
    @State private var resetCopied: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 4) {
            GlyphImage(glyph: glyph, size: 11)
                .frame(width: 12)
                .foregroundStyle(.tertiary)
            Text(label)
                .lineLimit(1)
                .truncationMode(.middle)
                .underline(hovering && url != nil)
                .tooltip(help)
            if let copyText {
                CopyButton(copied: copied, help: copyHelp) { copy(copyText) }
            }
            if url != nil {
                GlyphImage(glyph: .octicon("arrow-up-right-16"), size: 10)
            }
            if let suffix {
                Text(suffix)
                    .foregroundStyle(.tertiary)
            }
        }
        .foregroundStyle(hovering ? Color.primary : Color.secondary)
        .padding(.horizontal, 3)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.primary.opacity(hovering ? 0.08 : 0))
        )
        .padding(.horizontal, -3)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: activate)
    }

    private func activate() {
        if let url {
            Links.open(url)
        } else if let copyText {
            copy(copyText)
        }
    }

    private func copy(_ text: String) {
        Pasteboard.copy(text)
        copied = true
        resetCopied?.cancel()
        resetCopied = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled {
                copied = false
            }
        }
    }
}

/// A copy glyph that runs `onCopy`, and shows a check while `copied` is true.
///
/// A tap gesture, not a `Button`: a `Button`, or a view that takes focus on click,
/// misses the first click in the panel. Focus for activation only, the Space key, and
/// the button trait give keyboard and VoiceOver access without that cost.
struct CopyButton: View {
    let copied: Bool
    let help: String
    let onCopy: () -> Void

    var body: some View {
        GlyphImage(glyph: .octicon(copied ? "check-16" : "copy-16"), size: 10)
            .foregroundStyle(copied ? Color.green : Color.secondary)
            .frame(width: 14, height: 14)
            .contentShape(Rectangle())
            .onTapGesture(perform: onCopy)
            .focusable(interactions: .activate)
            .onKeyPress(.space) {
                onCopy()
                return .handled
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(copied ? "Copied" : help)
            .accessibilityAction { onCopy() }
            .tooltip(copied ? "Copied" : help)
    }
}

/// Writes plain text to the general pasteboard.
@MainActor
enum Pasteboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// Lines added in green and deleted in red, then a bar of five boxes in the same split.
struct DiffStatView: View {
    let stat: DiffStat

    var body: some View {
        let blocks = stat.blocks()
        HStack(spacing: 4) {
            Text("+\(DiffStat.compact(stat.additions))")
                .foregroundStyle(.green)
            Text("\u{2212}\(DiffStat.compact(stat.deletions))")
                .foregroundStyle(.red)
            HStack(spacing: 1) {
                box(.green, count: blocks.added)
                box(.red, count: blocks.deleted)
                box(.secondary.opacity(0.4), count: blocks.empty)
            }
        }
        .font(.caption.monospacedDigit())
        .tooltip(help)
    }

    private func box(_ style: some ShapeStyle, count: Int) -> some View {
        ForEach(0..<count, id: \.self) { _ in
            RoundedRectangle(cornerRadius: 1)
                .fill(style)
                .frame(width: 6, height: 6)
        }
    }

    private var help: String {
        let added = stat.additions == 1 ? "1 line added" : "\(stat.additions) lines added"
        let deleted = stat.deletions == 1 ? "1 line deleted" : "\(stat.deletions) lines deleted"
        return "\(added), \(deleted)"
    }
}

/// A single status glyph with a tooltip.
struct StatusBadge: View {
    let glyph: Glyph
    let tint: Color
    let help: String

    var body: some View {
        GlyphImage(glyph: glyph)
            .foregroundStyle(tint)
            .tooltip(help)
    }
}
