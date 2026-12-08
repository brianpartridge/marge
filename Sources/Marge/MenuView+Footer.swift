import AppKit
import MargeCore
import SwiftUI

/// The footer: refresh, budget, fleet, quotas, and the window buttons.
extension MenuView {
    var footer: some View {
        HStack(spacing: 10) {
            RefreshIndicator(
                isRefreshing: model.isRefreshing,
                lastRefresh: model.lastRefresh,
                rateLimit: model.rateLimit,
                nextPollInterval: model.nextPollInterval
            ) {
                Task { await model.refresh() }
            }
            if model.showsFleet {
                FleetSummary(
                    fleet: model.fleet, health: model.fleetHealth, host: model.fleetHost,
                    status: model.fleetStatus, isOpen: model.showsFleetInList
                ) {
                    model.toggleFleetList()
                }
            }
            if model.showsQuotas, !model.quotas.isEmpty {
                QuotaSummary(quotas: model.quotas, status: model.quotaStatus)
            }
            if let error = model.lastError, !model.pullRequests.isEmpty {
                GlyphImage(glyph: .octicon("alert-fill-16"))
                    .foregroundStyle(.red)
                    .tooltip(error)
            }
            Spacer()
            if isDetached {
                if model.presence.showsMenuBarItem {
                    Button {
                        model.attach()
                    } label: {
                        Image(systemName: "menubar.rectangle")
                    }
                    .buttonStyle(.borderless)
                    .tooltip("Attach back to the menu bar")
                }
            } else {
                Button(action: detach) {
                    Image(systemName: "macwindow")
                }
                .buttonStyle(.borderless)
                .tooltip(model.isDetached ? "Show the floating window" : "Detach into a floating window")
            }
            Button("Settings…", action: showSettings)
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
