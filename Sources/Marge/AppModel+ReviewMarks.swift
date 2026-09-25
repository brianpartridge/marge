import Foundation
import MargeCore

/// The owner's self-review marks.
extension AppModel {
    func markReviewed(_ pr: PullRequest) {
        reviewedHeads[pr.id.description] = pr.headSHA
        persistReviewedHeads()
    }

    func clearReviewed(_ pr: PullRequest) {
        reviewedHeads.removeValue(forKey: pr.id.description)
        persistReviewedHeads()
    }

    func isReviewed(_ pr: PullRequest) -> Bool {
        reviewedHeads[pr.id.description] == pr.headSHA
    }

    /// Drops marks for pull requests that are no longer open.
    func pruneReviewedHeads() {
        let open = Set(pullRequests.map(\.id.description))
        let pruned = reviewedHeads.filter { open.contains($0.key) }
        if pruned.count != reviewedHeads.count {
            reviewedHeads = pruned
            persistReviewedHeads()
        }
    }

    func persistReviewedHeads() {
        do {
            try store.save(reviewedHeads)
        } catch {
            lastError = "Cannot save review marks: \(error.localizedDescription)"
        }
    }
}
