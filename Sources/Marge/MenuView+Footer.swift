import AppKit
import MargeCore
import SwiftUI

/// The footer: refresh, budget, fleet, and the window buttons.
extension MenuView {
    var footer: some View {
        HStack(spacing: 10) {
            refreshControl
            if let lastRefresh = model.lastRefresh {
                Text("Updated \(lastRefresh, style: .relative) ago")
            }
            if let rateLimit = model.rateLimit {
                Text("API \(rateLimit.remaining)/\(rateLimit.limit)\(model.isSlowed ? " · slowed" : "")")
                    .foregroundStyle(model.isSlowed ? Color.orange : Color.secondary)
                    .tooltip(rateLimitHelp(rateLimit))
            }
            if model.showsFleet {
                FleetSummary(fleet: model.fleet, status: model.fleetStatus, isOpen: model.showsFleetInList) {
                    model.toggleFleetList()
                }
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
