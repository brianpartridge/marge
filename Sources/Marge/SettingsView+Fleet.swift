import SwiftUI

/// The CI fleet's runners token field, kept apart so the pane file stays short.
extension GitHubPane {
    /// A new token is sealed when the field settles. The saved token is never shown:
    /// opening it would ask for Touch ID.
    var runnersTokenField: some View {
        VStack(alignment: .leading, spacing: 6) {
            settingField("New runners token (fine-grained, read-only)", text: $runnersToken, secure: true) {
                let token = runnersToken.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !token.isEmpty else { return }
                Task {
                    await RunnersTokenStore.save(token)
                    runnersToken = ""
                    hasRunnersToken = RunnersTokenStore.hasToken
                    model.startFleetPolling()
                }
            }
            if hasRunnersToken {
                HStack(spacing: 8) {
                    Text("A token is saved. Touch ID unlocks it once per launch.")
                        .foregroundStyle(.secondary)
                    Button("Remove") {
                        Task {
                            await RunnersTokenStore.save("")
                            hasRunnersToken = RunnersTokenStore.hasToken
                            model.startFleetPolling()
                        }
                    }
                    .controlSize(.small)
                }
                .font(.caption)
            } else {
                Text("Needs read access to the organization's self-hosted runners. Touch ID unlocks it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            hasRunnersToken = RunnersTokenStore.hasToken
        }
    }
}
