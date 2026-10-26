import AppKit
import MargeCore
import SwiftUI

/// The fleet's work in the list: one lane per VM with its job, then the jobs that wait
/// for a runner, oldest first. Shown only while a job runs or waits.
struct FleetBlock: View {
    let fleet: FleetSnapshot

    var body: some View {
        SectionHeader(title: "CI fleet", count: fleet.running.count + fleet.queued.count)
        VStack(alignment: .leading, spacing: 4) {
            ForEach(fleet.vms) { vm in
                FleetLaneLine(name: vm.name, isRunning: vm.isRunning, job: fleet.job(on: vm))
            }
            ForEach(fleet.elsewhere) { job in
                FleetLaneLine(name: job.runnerName ?? "another runner", isRunning: true, job: job)
            }
            if !fleet.queued.isEmpty {
                Text("Waiting for a runner")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                ForEach(Array(fleet.queued.enumerated()), id: \.element.id) { index, job in
                    FleetQueuedLine(position: index + 1, job: job)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        Divider().padding(.leading, 12)
    }
}

/// `▣ macos-runner-1   Tests › Build (merge queue #98)   6 min`
struct FleetLaneLine: View {
    let name: String
    let isRunning: Bool
    let job: FleetJob?

    var body: some View {
        HStack(spacing: 6) {
            GlyphImage(glyph: .octicon("server-16"))
                .foregroundStyle(tint)
            Text(name)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let job {
                Text(job.summary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(Durations.since(job.since))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else {
                Text(isRunning ? "idle" : "stopped")
                    .foregroundStyle(isRunning ? Color.secondary : Color.red)
                Spacer(minLength: 4)
            }
        }
        .font(.caption)
        .contentShape(Rectangle())
        .onTapGesture {
            if let job {
                NSWorkspace.shared.open(job.url)
            }
        }
        .tooltip(help)
    }

    private var tint: Color {
        guard isRunning else { return .red }
        return job == nil ? .secondary : .green
    }

    private var help: String {
        guard let job else { return "\(name): \(isRunning ? "up, no job" : "not running")" }
        let running = "\(name) runs \(job.summary) for \(Durations.since(job.since))"
        return "\(running)\n\(job.repositoryName)\nClick to open the job"
    }
}

/// `2  ◷ Tests › Build (push on main)   waiting 3 min`
struct FleetQueuedLine: View {
    let position: Int
    let job: FleetJob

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
            Text("waiting \(Durations.since(job.since))")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.caption)
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.open(job.url) }
        .tooltip(
            "\(job.summary)\n\(job.repositoryName)\nIn line for \(Durations.since(job.since)). Click to open the job")
    }
}
