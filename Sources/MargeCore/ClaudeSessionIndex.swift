import Foundation

/// One Claude desktop app session, as recorded in its session file.
public struct ClaudeSession: Hashable, Sendable, Identifiable {
    /// The desktop session id, for example `local_651f1a14-...`.
    public let id: String
    public let title: String
    public let branch: String?
    public let cwd: String?
    public let lastActivityAt: Date
    public let isArchived: Bool
    public let pullRequests: [ClaudeSessionPullRequest]

    public init(
        id: String,
        title: String,
        branch: String? = nil,
        cwd: String? = nil,
        lastActivityAt: Date = .distantPast,
        isArchived: Bool = false,
        pullRequests: [ClaudeSessionPullRequest] = []
    ) {
        self.id = id
        self.title = title
        self.branch = branch
        self.cwd = cwd
        self.lastActivityAt = lastActivityAt
        self.isArchived = isArchived
        self.pullRequests = pullRequests
    }

    /// Opens the session in the Claude desktop app.
    public var link: URL {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return URL(string: "claude://claude.ai/epitaxy/\(encoded)")!
    }
}

/// A pull request a session worked on.
public struct ClaudeSessionPullRequest: Hashable, Sendable {
    /// `owner/repo`.
    public let repository: String
    public let number: Int
    public let branch: String?

    public init(repository: String, number: Int, branch: String? = nil) {
        self.repository = repository
        self.number = number
        self.branch = branch
    }
}

/// Reads the Claude desktop app's session files and matches them to pull requests.
///
/// The app keeps one JSON file per session under
/// `~/Library/Application Support/Claude/claude-code-sessions/`. The format is
/// internal to the app, so parsing is lenient: a file that does not fit is skipped.
public struct ClaudeSessionIndex: Hashable, Sendable {
    public let sessions: [ClaudeSession]

    public init(sessions: [ClaudeSession]) {
        self.sessions = sessions
    }

    public static let empty = ClaudeSessionIndex(sessions: [])

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Claude")
            .appending(path: "claude-code-sessions")
    }

    /// Loads every `local_*.json` file under `directory`. Missing directory gives an empty index.
    public static func load(from directory: URL = defaultDirectory) -> ClaudeSessionIndex {
        let fileManager = FileManager.default
        guard
            let enumerator = fileManager.enumerator(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
        else { return .empty }

        var sessions: [ClaudeSession] = []
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            guard name.hasPrefix("local_"), name.hasSuffix(".json") else { continue }
            guard let data = try? Data(contentsOf: url), let session = parse(data) else { continue }
            sessions.append(session)
        }
        return ClaudeSessionIndex(sessions: sessions)
    }

    /// Parses one session file. Returns nil when the file lacks a session id.
    public static func parse(_ data: Data) -> ClaudeSession? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let id = object["sessionId"] as? String, !id.isEmpty
        else { return nil }

        let pullRequests = (object["prs"] as? [[String: Any]] ?? []).compactMap { entry -> ClaudeSessionPullRequest? in
            guard let repository = entry["repo"] as? String, let number = integer(entry["prNumber"]) else { return nil }
            return ClaudeSessionPullRequest(repository: repository, number: number, branch: entry["branch"] as? String)
        }

        let activity = (object["lastActivityAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        return ClaudeSession(
            id: id,
            title: (object["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id,
            branch: object["branch"] as? String,
            cwd: object["cwd"] as? String,
            lastActivityAt: activity ?? .distantPast,
            isArchived: object["isArchived"] as? Bool ?? false,
            pullRequests: pullRequests
        )
    }

    private static func integer(_ value: Any?) -> Int? {
        switch value {
        case let number as Int: number
        case let number as Double: Int(number)
        case let text as String: Int(text)
        default: nil
        }
    }

    /// Sessions that worked on `pr`, most relevant first.
    ///
    /// A session matches when its PR list names the pull request. When no session
    /// does, a session whose branch is the head branch matches, as long as that
    /// session has no PRs in another repository. Open sessions sort before archived
    /// ones, then by last activity.
    public func sessions(for pr: PullRequest) -> [ClaudeSession] {
        let repository = pr.id.repositoryName
        let byNumber = sessions.filter { session in
            session.pullRequests.contains { $0.number == pr.id.number && sameRepository($0.repository, repository) }
        }
        let matches: [ClaudeSession]
        if byNumber.isEmpty {
            matches = sessions.filter { session in
                let onBranch =
                    session.branch == pr.headRef
                    || session.pullRequests.contains {
                        $0.branch == pr.headRef && sameRepository($0.repository, repository)
                    }
                let elsewhere = session.pullRequests.contains { !sameRepository($0.repository, repository) }
                return onBranch && !elsewhere
            }
        } else {
            matches = byNumber
        }
        return matches.sorted { lhs, rhs in
            if lhs.isArchived != rhs.isArchived { return !lhs.isArchived }
            return lhs.lastActivityAt > rhs.lastActivityAt
        }
    }

    private func sameRepository(_ lhs: String, _ rhs: String) -> Bool {
        lhs.caseInsensitiveCompare(rhs) == .orderedSame
    }
}
