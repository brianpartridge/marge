import MargeCore
import SwiftUI

/// The General pane of Settings: startup, appearance, and polling.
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
                LabeledContent("Menu bar counts") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(ListSection.allCases, id: \.self) { section in
                            Toggle(isOn: menuBarCountBinding(section)) {
                                HStack(spacing: 4) {
                                    GlyphImage(glyph: section.glyph)
                                    Text(section.title)
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                }
                .disabled(!model.presence.showsMenuBarItem)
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

    private func menuBarCountBinding(_ section: ListSection) -> Binding<Bool> {
        Binding(
            get: { model.showsMenuBarCount(for: section) },
            set: { model.setMenuBarCount(section, shown: $0) }
        )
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
