import Foundation

/// The parts of the REST issue timeline that Marge reads.
public struct TimelineEvent: Decodable, Sendable, Hashable {
    public struct Reviewer: Decodable, Sendable, Hashable {
        public let login: String?
        public let type: String?
    }

    public let event: String?
    public let createdAt: Date?
    public let requestedReviewer: Reviewer?

    enum CodingKeys: String, CodingKey {
        case event
        case createdAt = "created_at"
        case requestedReviewer = "requested_reviewer"
    }

    public init(event: String?, createdAt: Date?, requestedReviewer: Reviewer? = nil) {
        self.event = event
        self.createdAt = createdAt
        self.requestedReviewer = requestedReviewer
    }
}

public enum Copilot {
    /// Logins GitHub uses for the Copilot reviewer, in GraphQL and REST.
    public static let logins: Set<String> = ["copilot-pull-request-reviewer", "Copilot"]

    public static func isCopilot(_ login: String?) -> Bool {
        guard let login else { return false }
        return logins.contains(login)
    }

    /// True when Copilot started work after the latest request for its review.
    ///
    /// GitHub emits `review_requested` for Copilot, then `copilot_work_started`
    /// when the review begins, then a `reviewed` event when it ends.
    public static func hasStartedWork(after reviewedAt: Date?, events: [TimelineEvent]) -> Bool {
        let lastRequest =
            events
            .filter { $0.event == "review_requested" && isCopilot($0.requestedReviewer?.login) }
            .compactMap(\.createdAt)
            .max()
        let lastStart =
            events
            .filter { $0.event == "copilot_work_started" }
            .compactMap(\.createdAt)
            .max()
        guard let lastStart else { return false }
        if let lastRequest, lastStart < lastRequest {
            return false
        }
        if let reviewedAt, lastStart < reviewedAt {
            return false
        }
        return true
    }
}
