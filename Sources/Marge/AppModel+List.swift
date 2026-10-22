import Foundation
import MargeCore

/// How the rows are grouped and ordered.
extension AppModel {
    func section(for pr: PullRequest) -> ListSection {
        ListSection.of(pr, phase: phase(for: pr))
    }

    /// How many members of the pull request's stack are ready. Nil outside a stack.
    func stackReadiness(for pr: PullRequest) -> StackReadiness? {
        StackDetector.readiness(of: pr, in: pullRequests, phase: phase(for:))
    }

    /// The lowest unready pull request below this one in its stack, if any. Its row is muted.
    func stackBlocker(for pr: PullRequest) -> PullRequestID? {
        StackDetector.lowestUnreadyAncestor(of: pr, in: pullRequests, phase: phase(for:))
    }

    /// Pull requests grouped by section, most urgent phase first, then by repository and number.
    var sortedPullRequests: [PullRequest] {
        pullRequests.sorted { lhs, rhs in
            let lp = phase(for: lhs)
            let rp = phase(for: rhs)
            let ls = ListSection.of(lhs, phase: lp)
            let rs = ListSection.of(rhs, phase: rp)
            if ls != rs { return ls < rs }
            if lp != rp { return lp > rp }
            if lhs.id.repositoryName != rhs.id.repositoryName {
                return lhs.id.repositoryName < rhs.id.repositoryName
            }
            return lhs.id.number < rhs.id.number
        }
    }
}
