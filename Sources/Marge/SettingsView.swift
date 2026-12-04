import MargeCore
import SwiftUI

/// Settings as a fixed sidebar of panes with a detail form, like System Settings.
///
/// Only the sidebar's material extends under the transparent title bar. The rows
/// and the detail form respect the title bar's safe area, so nothing sits under
/// the window buttons. There is no heading, no toolbar, and no sidebar toggle.
struct SettingsView: View {
    let model: AppModel

    @AppStorage("settings.pane") private var paneRaw = SettingsPane.general.rawValue

    static let sidebarWidth: CGFloat = 200
    static let size = CGSize(width: 720, height: 480)

    private var pane: SettingsPane {
        SettingsPane(rawValue: paneRaw) ?? .general
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: Self.sidebarWidth)
                .background(VisualEffect(material: .sidebar).ignoresSafeArea())
            Divider()
                .ignoresSafeArea()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            Color.clear.frame(height: 12)
            ForEach(SettingsPane.allCases) { item in
                SidebarRow(pane: item, isSelected: item == pane) {
                    paneRaw = item.rawValue
                }
            }
            Spacer()
        }
        .padding(.horizontal, 10)
    }

    /// The form's background runs under the title bar, and its rows start below it,
    /// so the band under the window buttons matches the form, like System Settings.
    private var detail: some View {
        GeometryReader { geometry in
            Group {
                switch pane {
                case .general: GeneralPane(model: model)
                case .github: GitHubPane(model: model)
                case .review: ReviewPane()
                case .notifications: NotificationsPane(model: model)
                }
            }
            .formStyle(.grouped)
            .contentMargins(.top, geometry.safeAreaInsets.top, for: .scrollContent)
            .ignoresSafeArea(edges: .top)
        }
    }
}

/// One entry in the settings sidebar.
struct SidebarRow: View {
    let pane: SettingsPane
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(pane.title, systemImage: pane.symbolName)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isSelected ? Color.accentColor.opacity(0.85) : Color.clear)
                )
                .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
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
    @AppStorage(SettingsKey.activePollIntervalSeconds) private var activePollIntervalSeconds = SettingsKey
        .defaultActivePollIntervalSeconds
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
                intervalPicker("While the list is open, refresh every", $activePollIntervalSeconds)
                intervalPicker("While it is hidden, refresh every", $pollIntervalSeconds)
                Text(pollCostHelp)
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

    /// A picker over the offered intervals. The stored seconds snap to the nearest one.
    private func intervalPicker(_ title: String, _ seconds: Binding<Int>) -> some View {
        let snapped = Binding(
            get: { SettingsKey.nearestPollIntervalChoice(to: seconds.wrappedValue) },
            set: { seconds.wrappedValue = $0 }
        )
        return Picker(title, selection: snapped) {
            ForEach(SettingsKey.pollIntervalChoices, id: \.self) { choice in
                Text(Self.intervalTitle(choice)).tag(choice)
            }
        }
        .onChange(of: seconds.wrappedValue) {
            model.startPolling(refreshNow: false)
        }
    }

    static func intervalTitle(_ seconds: Int) -> String {
        if seconds < 60 {
            return "\(seconds) seconds"
        }
        let minutes = seconds / 60
        return minutes == 1 ? "1 minute" : "\(minutes) minutes"
    }

    /// The list query costs one point per refresh. Details cost more only for changed pull requests.
    private var pollCostHelp: String {
        let open = 3600 / SettingsKey.nearestPollIntervalChoice(to: activePollIntervalSeconds)
        let hidden = 3600 / SettingsKey.nearestPollIntervalChoice(to: pollIntervalSeconds)
        return "Showing the list refreshes at once. About \(open) of the 5,000 hourly API points while open "
            + "and \(hidden) while hidden, plus a few per changed pull request. "
            + "After 5 minutes without keyboard or mouse input, the hidden interval applies."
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
    @AppStorage(SettingsKey.fleetEnabled) private var fleetEnabled = true
    @AppStorage(SettingsKey.fleetLabel) private var fleetLabel = SettingsKey.defaultFleetLabel
    @AppStorage(SettingsKey.tartPath) private var tartPath = TartClient.defaultPath
    @AppStorage(SettingsKey.actionsQuotaEnabled) var actionsQuotaEnabled = true
    @AppStorage(SettingsKey.actionsIncludedMinutes) var actionsIncludedMinutes = ""
    @AppStorage(SettingsKey.xcodeCloudQuotaEnabled) var xcodeCloudQuotaEnabled = false
    @AppStorage(SettingsKey.ascPath) var ascPath = AscClient.defaultPath
    @AppStorage(SettingsKey.ascAppleID) var ascAppleID = ""
    @State var runnersToken = ""
    /// True when a runners token is sealed in the vault. The token itself is never shown.
    @State var hasRunnersToken = false
    /// Waits for typing to stop before the source is rebuilt.
    @State private var pendingApply: Task<Void, Never>?

    var body: some View {
        Form {
            Section("Pull requests") {
                settingField("Search query", text: $searchQuery)
                Text(
                    "A GitHub search. The default lists every open pull request you authored. "
                        + "Changes apply a moment after you stop typing."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section("Agents") {
                settingField("Agent commit email marker", text: $agentEmailMarker)
                Text("A pull request is agent-authored when a commit author email contains this text.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Tickets") {
                settingField("Linear workspace (blank uses links found in the pull request)", text: $linearWorkspace)
                Text(
                    "Ticket keys such as ENG-1707 in a title link to Linear. Issue numbers such as #42 link to GitHub."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section("CI fleet") {
                Toggle("Show the self-hosted CI fleet in the footer", isOn: $fleetEnabled)
                    .onChange(of: fleetEnabled) {
                        model.startFleetPolling()
                    }
                settingField("Runner label", text: $fleetLabel)
                settingField("Path to tart", text: $tartPath)
                runnersTokenField
                Text("\(Self.fleetCaption) \(model.fleetStatus).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            actionsQuotaSection
            xcodeCloudQuotaSection

            Section("Authentication") {
                settingField("Path to gh (blank searches the usual places)", text: $ghPath)
                Text("Marge reads the token from `gh auth token`. Run `gh auth login` first.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// A text field whose value is applied one second after the last keystroke, or on Return.
    /// The default action rebuilds the GitHub source.
    ///
    /// `AppStorage` saves every keystroke, so a field that only applied on Return left
    /// the running source on the old value when the window closed without Return.
    func settingField(
        _ title: String, text: Binding<String>, secure: Bool = false, apply: (() -> Void)? = nil
    ) -> some View {
        let run = {
            pendingApply?.cancel()
            pendingApply = nil
            if let apply {
                apply()
            } else {
                model.reconfigureSource()
            }
        }
        return Group {
            if secure {
                SecureField(title, text: text)
            } else {
                TextField(title, text: text)
            }
        }
        .onSubmit(run)
        .onChange(of: text.wrappedValue) {
            pendingApply?.cancel()
            pendingApply = Task {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                run()
            }
        }
    }

    private func applyNow() {
        pendingApply?.cancel()
        pendingApply = nil
        model.reconfigureSource()
    }
}

struct ReviewPane: View {
    @AppStorage(SettingsKey.requireCopilot) private var requireCopilot = true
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
                Toggle("Wait for Copilot review and its comments", isOn: $requireCopilot)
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
    @AppStorage(SettingsKey.notifyFleetHealth) private var notifyFleetHealth = true

    var body: some View {
        Form {
            Section("Notify me when") {
                Toggle("A pull request is ready for you", isOn: $notifyReadyForYou)
                Toggle("A whole stack is ready", isOn: $notifyStackReady)
                Toggle("A pull request merged or closed", isOn: $notifyMergeOutcome)
                Toggle("Auto-merge stopped or was blocked", isOn: $notifyAutoMergeStopped)
                Toggle("A pull request became blocked", isOn: $notifyBlocked)
                Toggle("A CI fleet runner is down for 5 minutes, or comes back", isOn: $notifyFleetHealth)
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
