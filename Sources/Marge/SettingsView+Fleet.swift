import SwiftUI

/// The CI fleet's runners token field and caption, kept apart so the pane file stays short.
extension GitHubPane {
    /// The keychain is read once, off the main thread, and written only when the field changes.
    var runnersTokenField: some View {
        settingField("Runners token (fine-grained, read-only)", text: $runnersToken, secure: true) {
            let token = runnersToken
            guard token != storedRunnersToken else { return }
            Task {
                await RunnersTokenStore.save(token)
                storedRunnersToken = token
                model.startFleetPolling()
            }
        }
        .task {
            let token = await RunnersTokenStore.load() ?? ""
            storedRunnersToken = token
            runnersToken = token
        }
    }

    static let fleetCaption = [
        "Jobs with the label come from the Actions API of your pull request repositories.",
        "Runners come from GitHub's runner list. The organization's list needs read access to its",
        "self-hosted runners: paste a fine-grained token with that permission, for the organization,",
        "and Marge uses it for the runner list only. Your login keychain keeps it as",
        "\"Marge GitHub runners token\". Until the app is code signed, macOS asks once per new build",
        "to allow access. Choose Always Allow.",
        "Without it, Marge tries the `gh` token, which needs an org admin's admin:org scope,",
        "then each repository's list, which needs repo admin.",
        "VMs on this Mac come from `tart list`, named after Tartelet's template.",
        "Click the fleet line in the footer to open or close the job list.",
    ].joined(separator: " ")
}
