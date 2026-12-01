import AppKit
import MargeCore
import SwiftUI

/// The fleet's work in the list: one lane per runner or VM with its job, then the jobs
/// that wait for a runner, oldest first.
struct FleetBlock: View {
    let fleet: FleetSnapshot
    /// Since when each down lane is down, by lane name.
    var downSince: [String: Date] = [:]
    let isCollapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        SectionHeader(
            title: "CI fleet",
            count: fleet.running.count + fleet.queued.count,
            isCollapsed: isCollapsed,
            onToggle: onToggle
        )
        if !isCollapsed {
            lanes
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            Divider().padding(.leading, 12)
        }
    }

    private var lanes: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(fleet.vms) { vm in
                let state = fleet.state(of: vm)
                FleetLaneLine(
                    name: vm.name, state: state, estimate: state.job.flatMap(fleet.estimate(for:)),
                    downSince: downSince[vm.name])
            }
            ForEach(fleet.elsewhere) { job in
                FleetLaneLine(
                    name: job.runnerName ?? "another runner", state: .running(job), estimate: fleet.estimate(for: job))
            }
            if !fleet.queued.isEmpty {
                Text("Waiting for a runner")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                ForEach(Array(fleet.queued.enumerated()), id: \.element.id) { index, job in
                    FleetQueuedLine(position: index + 1, job: job, estimate: fleet.estimate(for: job))
                }
            }
        }
    }
}

/// `▣ macos-runner-1   Tests › Build (merge queue #98)   ▬▬▬▭▭ 6 of ~12 min`
struct FleetLaneLine: View {
    let name: String
    let state: LaneState
    let estimate: JobEstimate?
    /// When a down lane went down. Its line shows `stopped 23 h`.
    var downSince: Date?

    private var job: FleetJob? { state.job }

    var body: some View {
        HStack(spacing: 6) {
            GlyphImage(glyph: .octicon("server-16"))
                .foregroundStyle(state.tint)
            Text(name)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let job {
                Text(job.summary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if let estimate, estimate.expected > 0 {
                    ProgressView(value: min(elapsed(job) / estimate.expected, 1))
                        .progressViewStyle(.linear)
                        .frame(width: 48)
                    Text("\(Durations.since(job.since)) of ~\(Durations.short(estimate.expected))")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text(Durations.since(job.since))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            } else {
                Text(stateText)
                    .foregroundStyle(state == .idle ? Color.secondary : state.tint)
                Spacer(minLength: 4)
            }
        }
        .font(.caption)
        .contentShape(Rectangle())
        .onTapGesture {
            if let job {
                Links.open(job.url)
            }
        }
        .tooltip(help)
    }

    private func elapsed(_ job: FleetJob) -> TimeInterval {
        job.since.map { Date.now.timeIntervalSince($0) } ?? 0
    }

    /// The state word, with the down time for a lane that is down.
    private var stateText: String {
        guard state.isDown, let downSince else { return state.title }
        return "\(state.title) \(Durations.since(downSince))"
    }

    private var help: String {
        guard let job else {
            guard state.isDown, let downSince else { return "\(name): \(state.detail)" }
            return "\(name): \(state.detail) for \(Durations.since(downSince))"
        }
        var lines = ["\(name) runs \(job.summary) for \(Durations.since(job.since))", job.repositoryName]
        if let estimate, estimate.expected > 0 {
            let typical = "Typical run time \(Durations.short(estimate.expected))"
            let finish = estimate.finishesIn > 0 ? "done in ~\(Durations.short(estimate.finishesIn))" : "overdue"
            lines.append("\(typical), \(finish)")
        }
        lines.append("Click to open the job")
        return lines.joined(separator: "\n")
    }
}

/// `2  ◷ Tests › Build (push on main)   waiting 3 min · starts in ~4 min`
struct FleetQueuedLine: View {
    let position: Int
    let job: FleetJob
    let estimate: JobEstimate?

    var body: some View {
        HStack(spacing: 6) {
            Text(String(position))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 14, alignment: .trailing)
            GlyphImage(glyph: .octicon("clock-16"))
                .foregroundStyle(.orange)
            Text(job.summary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Text(trailing)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.caption)
        .contentShape(Rectangle())
        .onTapGesture { Links.open(job.url) }
        .tooltip(help)
    }

    private var trailing: String {
        var text = "waiting \(Durations.since(job.since))"
        if let estimate {
            text += " · starts in ~\(Durations.short(estimate.startsIn))"
        }
        return text
    }

    private var help: String {
        var lines = [job.summary, job.repositoryName, "In line for \(Durations.since(job.since))"]
        if let estimate {
            let start = "A runner frees up in ~\(Durations.short(estimate.startsIn))"
            if estimate.expected > 0 {
                lines.append("\(start), done in ~\(Durations.short(estimate.finishesIn))")
            } else {
                lines.append(start)
            }
        }
        lines.append("Click to open the job")
        return lines.joined(separator: "\n")
    }
}
