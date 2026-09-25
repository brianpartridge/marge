import Foundation

/// One entry of the GitHub notifications feed that names a pull request.
public struct FeedEvent: Hashable, Sendable {
    public let id: PullRequestID
    public let reason: String
    public let updatedAt: Date

    public init(id: PullRequestID, reason: String, updatedAt: Date) {
        self.id = id
        self.reason = reason
        self.updatedAt = updatedAt
    }
}

/// Parses `GET /notifications` replies.
public enum FeedParser {
    private struct Entry: Decodable {
        struct Subject: Decodable {
            let type: String?
            let url: URL?
        }

        struct Repository: Decodable {
            let fullName: String?

            enum CodingKeys: String, CodingKey {
                case fullName = "full_name"
            }
        }

        let reason: String?
        let updatedAt: Date?
        let subject: Subject?
        let repository: Repository?

        enum CodingKeys: String, CodingKey {
            case reason
            case updatedAt = "updated_at"
            case subject
            case repository
        }
    }

    /// Pull request events newer than `since`, newest first.
    public static func events(from data: Data, since: Date) -> [FeedEvent] {
        guard let entries = try? GitHubAPI.decoder.decode([Entry].self, from: data) else { return [] }
        return
            entries
            .compactMap { entry -> FeedEvent? in
                guard entry.subject?.type == "PullRequest",
                    let updatedAt = entry.updatedAt, updatedAt > since,
                    let url = entry.subject?.url,
                    let number = Int(url.lastPathComponent),
                    let fullName = entry.repository?.fullName
                else { return nil }
                let parts = fullName.split(separator: "/", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { return nil }
                return FeedEvent(
                    id: PullRequestID(owner: parts[0], repository: parts[1], number: number),
                    reason: entry.reason ?? "unknown",
                    updatedAt: updatedAt
                )
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }
}

/// Polls the GitHub notifications feed as a cheap change trigger.
///
/// A reply of 304 Not Modified costs no rate limit. GitHub asks for a poll
/// interval in `X-Poll-Interval`, normally 60 seconds. Only entries newer than the
/// last poll count, so the first poll after launch never replays old activity.
public actor GitHubNotificationsFeed {
    public struct Poll: Sendable {
        public let events: [FeedEvent]
        /// Seconds to wait before the next poll.
        public let interval: TimeInterval
        public let notModified: Bool
    }

    private let api: GitHubAPI
    private var lastModified: String?
    private var lastSeen: Date

    public init(api: GitHubAPI, since: Date = .now) {
        self.api = api
        self.lastSeen = since
    }

    public func poll() async throws -> Poll {
        let reply = try await api.conditionalGet(
            path: "/notifications",
            query: [URLQueryItem(name: "all", value: "true"), URLQueryItem(name: "per_page", value: "50")],
            ifModifiedSince: lastModified
        )
        lastModified = reply.lastModified ?? lastModified
        let interval = TimeInterval(max(reply.pollInterval ?? 60, 60))
        guard let data = reply.data else {
            return Poll(events: [], interval: interval, notModified: true)
        }
        let events = FeedParser.events(from: data, since: lastSeen)
        if let newest = events.first?.updatedAt {
            lastSeen = newest
        }
        return Poll(events: events, interval: interval, notModified: false)
    }
}
