import AppKit
import MargeCore
import SwiftUI

/// The merge queues of the listed repositories, everyone's entries included.
struct MergeQueuesBlock: View {
    let queues: [RepositoryMergeQueue]
    let isCollapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        SectionHeader(
            title: "Merge queues",
            count: queues.reduce(0) { $0 + $1.entries.count },
            isCollapsed: isCollapsed,
            onToggle: onToggle
        )
        if !isCollapsed {
            ForEach(queues) { queue in
                MergeQueueRow(queue: queue)
                Divider().padding(.leading, 12)
            }
        }
    }
}

/// One repository's queue: a title line, then one line per entry in queue order.
struct MergeQueueRow: View {
    let queue: RepositoryMergeQueue

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                GlyphImage(glyph: .octicon("git-merge-queue-16"))
                    .foregroundStyle(.purple)
                Text(queue.repositoryName)
                Text(queue.branch)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if let drain = queue.estimatedDrainTime {
                    Text("clears in ~\(Durations.short(drain))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .tooltip("GitHub's estimate for the last entry to merge")
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { Links.open(queue.url) }
            .tooltip("Open the merge queue on GitHub")
            ForEach(queue.entries) { entry in
                MergeQueueEntryLine(entry: entry, total: queue.entries.count)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

/// `2  ● #110 Bump the logging library   you · 7 min in queue · ~14 min`
struct MergeQueueEntryLine: View {
    let entry: MergeQueueEntryInfo
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(String(entry.position))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 14, alignment: .trailing)
            GlyphImage(glyph: entry.state.glyph)
                .foregroundStyle(entry.state.tint)
            Text("#\(entry.number)")
            Text(entry.title)
                .fontWeight(entry.isOwn ? .semibold : .regular)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Text(trailing)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .font(.caption)
        .contentShape(Rectangle())
        .onTapGesture { Links.open(entry.url) }
        .tooltip(help)
    }

    private var trailing: String {
        var parts = [entry.isOwn ? "you" : entry.author]
        parts.append("\(Durations.short(Date.now.timeIntervalSince(entry.enqueuedAt))) in queue")
        if let eta = entry.estimatedTimeToMerge {
            parts.append("~\(Durations.short(eta))")
        }
        return parts.joined(separator: " · ")
    }

    private var help: String {
        var lines = ["Position \(entry.position) of \(total): \(entry.state.title)"]
        let waited = Durations.short(Date.now.timeIntervalSince(entry.enqueuedAt))
        lines.append("Queued \(waited) ago by \(entry.isOwn ? "you" : entry.author)")
        if let eta = entry.estimatedTimeToMerge {
            lines.append("GitHub estimates a merge in \(Durations.short(eta))")
        }
        lines.append("Click to open #\(entry.number)")
        return lines.joined(separator: "\n")
    }
}

/// The fleet line in the footer: busy VMs and the backlog, with the details in its
/// tooltip. A click opens or closes the fleet block under the list.
struct FleetSummary: View {
    let fleet: FleetSnapshot?
    let health: FleetHealth
    /// This Mac as a fleet host. A spare host gets a line in the tooltip.
    var host: FleetHost?
    let status: String
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            GlyphImage(glyph: .octicon("server-16"))
            Text(summary)
            Image(systemName: isOpen ? "chevron.down" : "chevron.up")
                .font(.system(size: 8, weight: .semibold))
        }
        .foregroundStyle(tint)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .tooltip(help)
    }

    /// `1/2 busy · 4 queued`, then `· 1 down 23 h` once a fault lasts past the threshold.
    private var summary: String {
        guard let fleet else { return "VMs" }
        if let since = health.lanesDownSince {
            return "\(fleet.summary) · \(health.downLanes.count) down \(Durations.since(since))"
        }
        if let since = health.tarteletMissingSince {
            return "\(fleet.summary) · Tartelet down \(Durations.since(since))"
        }
        return fleet.summary
    }

    private var tint: Color {
        guard let fleet else { return .secondary }
        if fleet.hasDownLane || health.isDegraded { return .red }
        return fleet.queued.isEmpty ? .secondary : .orange
    }

    private var help: String {
        guard let fleet else { return "CI fleet: \(status)" }
        var lines = ["CI fleet: \(fleet.summary)"] + health.problems(now: .now)
        for vm in fleet.vms {
            if let job = fleet.job(on: vm) {
                lines.append("\(vm.name): \(job.summary), \(Durations.since(job.since))")
            } else {
                lines.append("\(vm.name): \(fleet.state(of: vm).title)")
            }
        }
        for job in fleet.elsewhere {
            lines.append("\(job.runnerName ?? "another runner"): \(job.summary), \(Durations.since(job.since))")
        }
        if !fleet.queued.isEmpty {
            lines.append("Queued:")
            for job in fleet.queued {
                var line = "  \(job.summary), waiting \(Durations.since(job.since))"
                if let estimate = fleet.estimate(for: job) {
                    line += ", starts in ~\(Durations.short(estimate.startsIn))"
                }
                lines.append(line)
            }
        }
        if let note = host?.note {
            lines.append(note)
        }
        lines.append(status)
        lines.append(isOpen ? "Click to close the job list" : "Click to list the jobs under the pull requests")
        return lines.joined(separator: "\n")
    }
}

/// Short durations for rows and tooltips.
enum Durations {
    /// `45 s`, `7 min`, or `1 h 5 min`.
    static func short(_ seconds: TimeInterval) -> String {
        FleetHealth.duration(seconds)
    }

    /// The time since a date, or a dash without one.
    static func since(_ date: Date?) -> String {
        guard let date else { return "–" }
        return short(Date.now.timeIntervalSince(date))
    }
}
