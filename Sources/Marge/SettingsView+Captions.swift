import SwiftUI

/// Long captions, kept apart so the pane files stay short.
extension GitHubPane {
    static let fleetCaption = [
        "Jobs with the label come from the Actions API of your pull request repositories.",
        "Runners come from GitHub's runner list. The organization's list needs read access to its",
        "self-hosted runners: paste a fine-grained token with that permission, for the organization,",
        "and Marge uses it for the runner list only. The file",
        "`~/Library/Application Support/Marge/runners-token` keeps it, readable by you alone.",
        "Without it, Marge tries the `gh` token, which needs an org admin's admin:org scope,",
        "then each repository's list, which needs repo admin.",
        "VMs on this Mac come from `tart list`, named after Tartelet's template.",
        "Click the fleet line in the footer to open or close the job list.",
    ].joined(separator: " ")
}
