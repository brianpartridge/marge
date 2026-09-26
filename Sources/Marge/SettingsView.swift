import MargeCore
import SwiftUI

/// Settings as a sidebar of panes with a detail form, like System Settings.
struct SettingsView: View {
    let model: AppModel

    @AppStorage("settings.pane") private var paneRaw = SettingsPane.general.rawValue

    private var pane: Binding<SettingsPane> {
        Binding(
            get: { SettingsPane(rawValue: paneRaw) ?? .general },
            set: { paneRaw = $0.rawValue }
        )
    }

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: pane) { pane in
                Label(pane.title, systemImage: pane.symbolName)
                    .tag(pane)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 220)
        } detail: {
            Group {
                switch pane.wrappedValue {
                case .general: GeneralPane(model: model)
                case .github: GitHubPane(model: model)
                case .review: ReviewPane()
                case .notifications: NotificationsPane(model: model)
                }
            }
            .formStyle(.grouped)
        }
        .frame(minWidth: 680, idealWidth: 720, minHeight: 440, idealHeight: 480)
    }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case general
    case github
    case review
    case notifications

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .github: "GitHub"
        case .review: "Review Gates"
        case .notifications: "Notifications"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .github: "chevron.left.forwardslash.chevron.right"
        case .review: "checklist"
        case .notifications: "bell.badge"
        }
    }
}

// MARK: - Panes

struct GeneralPane: View {
    let model: AppModel

    @AppStorage(SettingsKey.pollIntervalSeconds) private var pollIntervalSeconds = SettingsKey
        .defaultPollIntervalSeconds
    @AppStorage(SettingsKey.useFeedTrigger) private var useFeedTrigger = true
    @State private var startsAtLogin = LoginItem.isEnabled
    @State private var loginItemError: String?

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Start Marge at login", isOn: $startsAtLogin)
                    .disabled(!LoginItem.isAvailable)
                    .onChange(of: startsAtLogin) { _, enabled in
                        do {
                            try LoginItem.setEnabled(enabled)
                            loginItemError = nil
                        } catch {
                            loginItemError = error.localizedDescription
                            startsAtLogin = LoginItem.isEnabled
                        }
                    }
                Text(loginItemError ?? LoginItem.statusText)
                    .font(.caption)
                    .foregroundStyle(loginItemError == nil ? Color.secondary : Color.red)
            }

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
        }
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

struct GitHubPane: View {
    let model: AppModel

    @AppStorage(SettingsKey.searchQuery) private var searchQuery = SettingsKey.defaultSearchQuery
    @AppStorage(SettingsKey.ghPath) private var ghPath = ""
    @AppStorage(SettingsKey.agentEmailMarker) private var agentEmailMarker = SettingsKey.defaultAgentEmailMarker
    @AppStorage(SettingsKey.linearWorkspace) private var linearWorkspace = ""

    var body: some View {
        Form {
            Section("Pull requests") {
                TextField("Search query", text: $searchQuery)
                    .onSubmit(model.reconfigureSource)
                Text("A GitHub search. The default lists every open pull request you authored.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Agents") {
                TextField("Agent commit email marker", text: $agentEmailMarker)
                    .onSubmit(model.reconfigureSource)
                Text("A pull request is agent-authored when a commit author email contains this text.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Tickets") {
                TextField("Linear workspace (blank uses links found in the pull request)", text: $linearWorkspace)
                    .onSubmit(model.reconfigureSource)
                Text(
                    "Ticket keys such as SILO-1707 in a title link to Linear. Issue numbers such as #42 link to GitHub."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section("Authentication") {
                TextField("Path to gh (blank searches the usual places)", text: $ghPath)
                    .onSubmit(model.reconfigureSource)
                Text("Marge reads the token from `gh auth token`. Run `gh auth login` first.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct ReviewPane: View {
    @AppStorage(SettingsKey.requireCopilot) private var requireCopilot = true
    @AppStorage(SettingsKey.copilotBluePasses) private var copilotBluePasses = true
    @AppStorage(SettingsKey.requireResolvedThreads) private var requireResolvedThreads = true
    @AppStorage(SettingsKey.includeDrafts) private var includeDrafts = false
    @AppStorage(SettingsKey.agentOnly) private var agentOnly = true

    var body: some View {
        Form {
            Section("Who needs your review") {
                Toggle("Only agent-authored pull requests need my review", isOn: $agentOnly)
                Toggle("Include drafts", isOn: $includeDrafts)
            }

            Section("Gates before a pull request is ready for you") {
                Toggle("Wait for Copilot review", isOn: $requireCopilot)
                Toggle("Copilot \u{1F535} \"needs a closer look\" counts as ready", isOn: $copilotBluePasses)
                    .disabled(!requireCopilot)
                Toggle("Wait for all threads to be resolved", isOn: $requireResolvedThreads)
                Text("CI must pass, the branch must have no conflicts, and nobody may have requested changes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct NotificationsPane: View {
    let model: AppModel

    @AppStorage(SettingsKey.notifyReadyForYou) private var notifyReadyForYou = true
    @AppStorage(SettingsKey.notifyStackReady) private var notifyStackReady = true
    @AppStorage(SettingsKey.notifyMergeOutcome) private var notifyMergeOutcome = true
    @AppStorage(SettingsKey.notifyAutoMergeStopped) private var notifyAutoMergeStopped = true
    @AppStorage(SettingsKey.notifyBlocked) private var notifyBlocked = false

    var body: some View {
        Form {
            Section("Notify me when") {
                Toggle("A pull request is ready for you", isOn: $notifyReadyForYou)
                Toggle("A whole stack is ready", isOn: $notifyStackReady)
                Toggle("A pull request merged or closed", isOn: $notifyMergeOutcome)
                Toggle("Auto-merge stopped or was blocked", isOn: $notifyAutoMergeStopped)
                Toggle("A pull request became blocked", isOn: $notifyBlocked)
            }

            Section {
                HStack {
                    Button("Send Test Notification", action: model.sendTestNotification)
                    if !Notifier.shared.isAvailable {
                        Text("Needs the bundled app (make run).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
