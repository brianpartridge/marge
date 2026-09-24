import MargeCore
import SwiftUI

struct SettingsView: View {
    let model: AppModel

    @AppStorage(SettingsKey.pollIntervalSeconds) private var pollIntervalSeconds = SettingsKey
        .defaultPollIntervalSeconds
    @AppStorage(SettingsKey.searchQuery) private var searchQuery = SettingsKey.defaultSearchQuery
    @AppStorage(SettingsKey.ghPath) private var ghPath = ""
    @AppStorage(SettingsKey.agentEmailMarker) private var agentEmailMarker = SettingsKey.defaultAgentEmailMarker
    @AppStorage(SettingsKey.requireCopilot) private var requireCopilot = true
    @AppStorage(SettingsKey.requireApproval) private var requireApproval = false
    @AppStorage(SettingsKey.requireResolvedThreads) private var requireResolvedThreads = true
    @AppStorage(SettingsKey.includeDrafts) private var includeDrafts = false
    @AppStorage(SettingsKey.agentOnly) private var agentOnly = true

    var body: some View {
        Form {
            Section("Polling") {
                Stepper(
                    value: $pollIntervalSeconds,
                    in: SettingsKey.minimumPollIntervalSeconds...SettingsKey.maximumPollIntervalSeconds,
                    step: 30
                ) {
                    Text("Refresh every \(pollIntervalSeconds) seconds")
                }
                .onChange(of: pollIntervalSeconds) {
                    model.startPolling()
                }
                Text("Opening the menu also refreshes when the last refresh is older than 10 seconds.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("GitHub") {
                TextField("Search query", text: $searchQuery)
                    .onSubmit(model.reconfigureSource)
                TextField("Path to gh (blank searches the usual places)", text: $ghPath)
                    .onSubmit(model.reconfigureSource)
                TextField("Agent commit email marker", text: $agentEmailMarker)
                    .onSubmit(model.reconfigureSource)
                Text("Marge reads the token from `gh auth token`. Run `gh auth login` first.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Self-review gates") {
                Toggle("Only agent-authored pull requests need my review", isOn: $agentOnly)
                Toggle("Wait for Copilot review", isOn: $requireCopilot)
                Toggle("Wait for reviewer approval", isOn: $requireApproval)
                Toggle("Wait for all threads to be resolved", isOn: $requireResolvedThreads)
                Toggle("Include drafts", isOn: $includeDrafts)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .padding()
    }
}
