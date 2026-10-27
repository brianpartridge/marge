import MargeCore
import SwiftUI

extension Phase {
    var title: String {
        switch self {
        case .draft: "Draft"
        case .working: "Working"
        case .waitingForReview: "Waiting for review"
        case .merging: "Merging"
        case .readyToMerge: "Ready to merge"
        case .blocked: "Blocked"
        case .needsSelfReview: "Needs your review"
        }
    }

    var glyph: Glyph {
        switch self {
        case .draft: .octicon("git-pull-request-draft-16")
        case .working: .octicon("clock-16")
        case .waitingForReview: .octicon("people-16")
        case .merging: .octicon("git-merge-16")
        case .readyToMerge: .octicon("check-circle-fill-16")
        case .blocked: .octicon("alert-fill-16")
        case .needsSelfReview: .octicon("eye-16")
        }
    }

    var tint: Color {
        switch self {
        case .draft: .secondary
        case .working: .yellow
        case .waitingForReview: .teal
        case .merging: .purple
        case .readyToMerge: .green
        case .blocked: .red
        case .needsSelfReview: .blue
        }
    }
}

extension ListSection {
    var glyph: Glyph {
        switch self {
        case .merging: .octicon("git-merge-queue-16")
        case .readyForYou: .octicon("eye-16")
        case .waitingForOthers: .octicon("people-16")
        case .wip: .octicon("tools-16")
        }
    }

    var tint: Color {
        switch self {
        case .merging: .purple
        case .readyForYou: .blue
        case .waitingForOthers: .teal
        case .wip: .secondary
        }
    }
}

extension MergeIndicator {
    var glyph: Glyph {
        switch self {
        case .queued: .octicon("git-merge-queue-16")
        case .autoMerge: .octicon("git-merge-16")
        case .draft: .octicon("git-pull-request-draft-16")
        case .ready: .octicon("git-pull-request-16")
        }
    }

    var tint: Color {
        switch self {
        case .queued(let entry): entry.state == .unmergeable ? .red : .purple
        case .autoMerge: .purple
        case .draft: .secondary
        case .ready: .green
        }
    }

    var help: String {
        switch self {
        case .queued(let entry): "In the merge queue, position \(entry.position): \(entry.state.title)"
        case .autoMerge: "Auto-merge is on. GitHub merges it when its requirements pass."
        case .draft: "Draft pull request"
        case .ready: "Ready for review, not a draft"
        }
    }
}

extension MergeQueueState {
    var title: String {
        switch self {
        case .queued: "waiting its turn"
        case .awaitingChecks: "checks running"
        case .mergeable: "ready to merge"
        case .unmergeable: "cannot merge"
        case .locked: "merging now"
        case .unknown: "state unknown"
        }
    }

    var glyph: Glyph {
        switch self {
        case .queued: .octicon("clock-16")
        case .awaitingChecks: .octicon("dot-fill-16")
        case .mergeable: .octicon("check-circle-fill-16")
        case .unmergeable: .octicon("x-circle-fill-16")
        case .locked: .octicon("git-merge-16")
        case .unknown: .octicon("circle-16")
        }
    }

    var tint: Color {
        switch self {
        case .queued: .secondary
        case .awaitingChecks: .yellow
        case .mergeable: .green
        case .unmergeable: .red
        case .locked: .purple
        case .unknown: .secondary
        }
    }
}

extension CopilotReviewState {
    var title: String {
        switch self {
        case .none: "not requested"
        case .requested: "requested"
        case .inProgress: "reviewing"
        case .red: "changes required"
        case .yellow: "changes recommended"
        case .blue: "needs a closer look"
        case .green: "approval recommended"
        }
    }

    var glyph: Glyph {
        switch self {
        case .none, .requested, .inProgress, .blue, .green: .octicon("copilot-16")
        case .yellow: .octicon("copilot-warning-16")
        case .red: .octicon("copilot-error-16")
        }
    }

    var tint: Color {
        switch self {
        case .none: .secondary.opacity(0.4)
        case .requested: .secondary
        case .inProgress: .yellow
        case .red: .red
        case .yellow: .yellow
        case .blue: .blue
        case .green: .green
        }
    }
}

extension ReviewDecision {
    var title: String {
        switch self {
        case .none: "none"
        case .reviewRequired: "review required"
        case .changesRequested: "changes requested"
        case .approved: "approved"
        }
    }

    var glyph: Glyph {
        switch self {
        // Octicons has no person glyph that carries a state, so these stay SF Symbols.
        case .none: .symbol("person")
        case .reviewRequired: .symbol("person.badge.clock")
        case .changesRequested: .symbol("person.badge.minus")
        case .approved: .symbol("person.fill.checkmark")
        }
    }

    var tint: Color {
        switch self {
        case .none: .secondary.opacity(0.4)
        case .reviewRequired: .yellow
        case .changesRequested: .red
        case .approved: .green
        }
    }
}

extension LaneState {
    /// Green with work, gray idle, orange while a runner registers, red when down.
    var tint: Color {
        switch self {
        case .running, .busy: .green
        case .idle: .secondary
        case .starting: .orange
        case .stopped, .offline: .red
        }
    }
}

extension PollingBackoff.BudgetLevel {
    /// Gray with a healthy budget, orange when slowed, red when polling waits for the reset.
    var tint: Color {
        switch self {
        case .normal: .secondary
        case .low: .orange
        case .exhausted: .red
        }
    }
}

extension CIState {
    var glyph: Glyph {
        switch self {
        case .none: .octicon("circle-16")
        case .queued: .octicon("clock-16")
        case .inProgress: .octicon("dot-fill-16")
        case .failed: .octicon("x-circle-fill-16")
        case .passed: .octicon("check-circle-fill-16")
        }
    }

    var tint: Color {
        switch self {
        case .none: .secondary.opacity(0.4)
        case .queued: .secondary
        case .inProgress: .yellow
        case .failed: .red
        case .passed: .green
        }
    }
}
