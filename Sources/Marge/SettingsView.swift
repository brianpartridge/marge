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
    @AppStorage(SettingsKey.copilotBluePasses) private var copilotBluePasses = true
    @AppStorage(SettingsKey.useFeedTrigger) private var useFeedTrigger = true
    @AppStorage(SettingsKey.requireResolvedThreads) private var requireResolvedThreads = true
    @AppStorage(SettingsKey.includeDrafts) private var includeDrafts = false
    @AppStorage(SettingsKey.agentOnly) private var agentOnly = true
    @AppStorage(SettingsKey.notifyReadyForYou) private var notifyReadyForYou = true
    @AppStorage(SettingsKey.notifyStackReady) private var notifyStackReady = true
    @AppStorage(SettingsKey.notifyMergeOutcome) private var notifyMergeOutcome = true
    @AppStorage(SettingsKey.notifyAutoMergeStopped) private var notifyAutoMergeStopped = true
    @AppStorage(SettingsKey.notifyBlocked) private var notifyBlocked = false

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Show Marge in", selection: presenceBinding) {
                    ForEach(AppPresence.allCases) { presence in
                        Text(presence.title).tag(presence)
                    }
                }
                .pickerStyle(.segmented)
                Text(presenceHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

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
                Toggle("Refresh early when GitHub reports pull request activity", isOn: $useFeedTrigger)
                    .onChange(of: useFeedTrigger) {
                        model.startFeedPolling()
                    }
                Text(
                    "Polls the notifications feed every 60 seconds. "
                        + "Unchanged replies cost no API budget. \(model.feedStatus)."
                )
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

            Section("Notifications") {
                Toggle("A pull request is ready for you", isOn: $notifyReadyForYou)
                Toggle("A whole stack is ready", isOn: $notifyStackReady)
                Toggle("A pull request merged or closed", isOn: $notifyMergeOutcome)
                Toggle("Auto-merge stopped or was blocked", isOn: $notifyAutoMergeStopped)
                Toggle("A pull request became blocked", isOn: $notifyBlocked)
                HStack {
                    Button("Send Test Notification", action: model.sendTestNotification)
                    if !Notifier.shared.isAvailable {
                        Text("Needs the bundled app (make run).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Self-review gates") {
                Toggle("Only agent-authored pull requests need my review", isOn: $agentOnly)
                Toggle("Wait for Copilot review", isOn: $requireCopilot)
                Toggle("Copilot \u{1F535} \"needs a closer look\" counts as ready", isOn: $copilotBluePasses)
                    .disabled(!requireCopilot)
                Toggle("Wait for all threads to be resolved", isOn: $requireResolvedThreads)
                Toggle("Include drafts", isOn: $includeDrafts)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .padding()
    }

    private var presenceBinding: Binding<AppPresence> {
        Binding(get: { model.presence }, set: { model.setPresence($0) })
    }

    private var presenceHelp: String {
        switch model.presence {
        case .menuBar: "The list drops down from the menu bar item. Drag it away to get a floating window."
        case .dock: "The list lives in a floating window. Click the Dock icon to show it."
        case .both: "The menu bar item and the Dock icon both open the list."
        }
    }
}
