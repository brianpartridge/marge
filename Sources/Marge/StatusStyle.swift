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

    var symbolName: String {
        switch self {
        case .draft: "pencil"
        case .working: "clock"
        case .waitingForReview: "person.2"
        case .merging: "bolt"
        case .readyToMerge: "checkmark.circle.fill"
        case .blocked: "exclamationmark.triangle.fill"
        case .needsSelfReview: "eye.fill"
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
    var symbolName: String {
        switch self {
        case .readyForYou: "eye"
        case .waitingForOthers: "person.2"
        case .wip: "hammer"
        }
    }

    var tint: Color {
        switch self {
        case .readyForYou: .blue
        case .waitingForOthers: .teal
        case .wip: .secondary
        }
    }
}

extension MergeIndicator {
    var symbolName: String {
        switch self {
        case .queued: "list.number"
        case .autoMerge: "bolt.fill"
        case .draft: "pencil"
        case .ready: "doc.text.magnifyingglass"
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

    var symbolName: String {
        switch self {
        case .none: "sparkles"
        case .requested: "sparkles"
        case .inProgress: "sparkles"
        case .red, .yellow, .blue, .green: "sparkles"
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

    var symbolName: String {
        switch self {
        case .none: "person"
        case .reviewRequired: "person.badge.clock"
        case .changesRequested: "person.badge.minus"
        case .approved: "person.fill.checkmark"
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

extension CIState {
    var symbolName: String {
        switch self {
        case .none: "circle.dashed"
        case .queued: "clock"
        case .inProgress: "circle.dotted"
        case .failed: "xmark.circle.fill"
        case .passed: "checkmark.circle.fill"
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
