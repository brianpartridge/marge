import AppKit
import MargeCore
import SwiftUI

/// The pop-down content under the menu bar item.
struct MenuView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
        .frame(width: 460)
        .onAppear(perform: model.refreshIfStale)
    }

    private var header: some View {
        HStack {
            Text("Marge")
                .font(.headline)
            Spacer()
            RollupSummary(rollup: model.rollup)
            if model.isRefreshing {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button {
                    Task { await model.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh now")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var content: some View {
        if let error = model.lastError, model.pullRequests.isEmpty {
            Text(error)
                .font(.callout)
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        } else if model.pullRequests.isEmpty {
            Text(model.lastRefresh == nil ? "Loading…" : "No open pull requests")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 24)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(model.sortedPullRequests) { pr in
                        PullRequestRow(
                            pr: pr,
                            phase: model.phase(for: pr),
                            isReviewed: model.isReviewed(pr),
                            onMarkReviewed: { model.markReviewed(pr) },
                            onClearReviewed: { model.clearReviewed(pr) }
                        )
                        Divider().padding(.leading, 12)
                    }
                }
            }
            .frame(maxHeight: 520)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let lastRefresh = model.lastRefresh {
                Text("Updated \(lastRefresh, style: .relative) ago")
            }
            if let rateLimit = model.rateLimit {
                Text("API \(rateLimit.remaining)/\(rateLimit.limit)")
                    .help("GitHub rate limit resets \(rateLimit.resetAt, style: .relative) from now")
            }
            if let error = model.lastError, !model.pullRequests.isEmpty {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.red)
                    .help(error)
            }
            Spacer()
            SettingsLink {
                Text("Settings…")
            }
            .buttonStyle(.borderless)
            Button("Quit") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.borderless)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

/// Compact counts shown in the header.
struct RollupSummary: View {
    let rollup: Rollup

    var body: some View {
        HStack(spacing: 8) {
            count(.needsSelfReview)
            count(.blocked)
            count(.working)
        }
        .font(.caption)
    }

    @ViewBuilder
    private func count(_ phase: Phase) -> some View {
        let value = rollup.count(phase)
        if value > 0 {
            Label(String(value), systemImage: phase.symbolName)
                .foregroundStyle(phase.tint)
                .help(phase.title)
        }
    }
}
