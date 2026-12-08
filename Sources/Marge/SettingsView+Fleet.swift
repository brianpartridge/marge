import SwiftUI

/// The CI fleet's runners token field and caption, kept apart so the pane file stays short.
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
            }
        }
        .task {
            hasRunnersToken = RunnersTokenStore.hasToken
        }
    }

    static let fleetCaption = [
        "Jobs with the label come from the Actions API of your pull request repositories.",
        "Runners come from GitHub's runner list. The organization's list needs read access to its",
        "self-hosted runners: paste a fine-grained token with that permission, for the organization,",
        "and Marge uses it for the runner list only. Marge seals the token with a key in the",
        "Secure Enclave and keeps only the sealed form, in its Application Support folder.",
        "Touch ID, or your login password, unlocks it once per launch.",
        "Without it, Marge tries the `gh` token, which needs an org admin's admin:org scope,",
        "then each repository's list, which needs repo admin.",
        "VMs on this Mac come from `tart list`, named after Tartelet's template.",
        "When Tartelet is quit and does not start its VMs on launch, this Mac is a spare host,",
        "and Marge leaves its VMs out.",
        "Click the fleet line in the footer to open or close the job list.",
    ].joined(separator: " ")
}
