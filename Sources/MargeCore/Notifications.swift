import Foundation

/// The part of a pull request's state that notifications compare between refreshes.
public struct RowState: Hashable, Sendable, Codable {
    public let id: PullRequestID
    public let title: String
    public let url: URL
    public let phase: Phase
    public let autoMergeEnabled: Bool
    /// Identifies the stack. Nil outside a stack.
    public let stackKey: String?
    /// True when every member of the stack is ready.
    public let stackComplete: Bool

    public init(
        id: PullRequestID,
        title: String,
        url: URL,
        phase: Phase,
        autoMergeEnabled: Bool = false,
        stackKey: String? = nil,
        stackComplete: Bool = false
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.phase = phase
        self.autoMergeEnabled = autoMergeEnabled
        self.stackKey = stackKey
        self.stackComplete = stackComplete
    }

    public var section: ListSection { ListSection(phase: phase) }

    /// Builds the state for one pull request.
    public static func make(
        _ pr: PullRequest,
        phase: Phase,
        readiness: StackReadiness?
    ) -> RowState {
        RowState(
            id: pr.id,
            title: pr.title,
            url: pr.url,
            phase: phase,
            autoMergeEnabled: pr.autoMergeEnabled,
            stackKey: pr.stack.map { $0.members.map(\.description).joined(separator: ",") },
            stackComplete: readiness?.isComplete ?? false
        )
    }
}

/// What happened to a pull request that left the open list.
public enum PullRequestOutcome: String, Sendable, Codable {
    case merged
    case closed
    case open
    case unknown
}

/// The outcome plus who caused it.
public struct PullRequestClosure: Hashable, Sendable {
    public let outcome: PullRequestOutcome
    /// True when the token owner merged or closed it. Their own actions are not news.
    public let byViewer: Bool

    public init(outcome: PullRequestOutcome, byViewer: Bool = false) {
        self.outcome = outcome
        self.byViewer = byViewer
    }
}

public enum NotificationKind: String, Sendable, Codable, CaseIterable {
    case readyForYou
    case stackReady
    case merged
    case closed
    case autoMergeStopped
    case blocked
    case fleetHealth
}

/// One notification to post.
public struct NotificationEvent: Hashable, Sendable {
    public let kind: NotificationKind
    public let title: String
    public let body: String
    public let url: URL
    /// Stable per pull request and kind, so a repeat replaces the earlier banner.
    public let identifier: String

    public init(kind: NotificationKind, title: String, body: String, url: URL, identifier: String) {
        self.kind = kind
        self.title = title
        self.body = body
        self.url = url
        self.identifier = identifier
    }
}

/// Which events post a notification.
public struct NotificationSettings: Hashable, Sendable {
    public var readyForYou: Bool
    public var stackReady: Bool
    public var mergeOutcome: Bool
    public var autoMergeStopped: Bool
    public var blocked: Bool
    public var fleetHealth: Bool

    public init(
        readyForYou: Bool = true,
        stackReady: Bool = true,
        mergeOutcome: Bool = true,
        autoMergeStopped: Bool = true,
        blocked: Bool = false,
        fleetHealth: Bool = true
    ) {
        self.readyForYou = readyForYou
        self.stackReady = stackReady
        self.mergeOutcome = mergeOutcome
        self.autoMergeStopped = autoMergeStopped
        self.blocked = blocked
        self.fleetHealth = fleetHealth
    }

    public static let `default` = NotificationSettings()

    public func allows(_ kind: NotificationKind) -> Bool {
        switch kind {
        case .readyForYou: readyForYou
        case .stackReady: stackReady
        case .merged, .closed: mergeOutcome
        case .autoMergeStopped: autoMergeStopped
        case .blocked: blocked
        case .fleetHealth: fleetHealth
        }
    }
}

/// Turns the difference between two refreshes into notification events.
///
/// With no earlier state at all (the very first refresh ever) nothing is posted,
/// so a fresh install does not announce every open pull request.
public enum NotificationPlanner {
    public static func plan(
        before: [PullRequestID: RowState],
        after: [PullRequestID: RowState],
        outcomes: [PullRequestID: PullRequestClosure],
        settings: NotificationSettings = .default
    ) -> [NotificationEvent] {
        guard !before.isEmpty else { return [] }
        var events: [NotificationEvent] = []

        for (id, now) in after {
            let old = before[id]
            if now.section == .readyForYou, old?.section != .readyForYou {
                events.append(event(.readyForYou, "Ready for you", now))
            }
            if now.phase == .blocked, let old, old.phase != .blocked {
                events.append(event(.blocked, "Blocked", now))
            }
            if let old, old.autoMergeEnabled, !now.autoMergeEnabled {
                events.append(event(.autoMergeStopped, "Auto-merge stopped", now))
            } else if let old, old.phase == .merging, now.phase == .blocked {
                events.append(event(.autoMergeStopped, "Auto-merge blocked", now))
            }
        }

        events.append(contentsOf: stackEvents(before: before, after: after))
        events.append(contentsOf: closureEvents(before: before, after: after, outcomes: outcomes))

        return
            events
            .filter { settings.allows($0.kind) }
            .sorted { ($0.kind.rawValue, $0.identifier) < ($1.kind.rawValue, $1.identifier) }
    }

    private static func event(_ kind: NotificationKind, _ title: String, _ state: RowState) -> NotificationEvent {
        NotificationEvent(
            kind: kind,
            title: title,
            body: "\(state.id) \(state.title)",
            url: state.url,
            identifier: "\(kind.rawValue):\(state.id)"
        )
    }

    /// Merged or closed pull requests, unless the owner did it themselves.
    private static func closureEvents(
        before: [PullRequestID: RowState],
        after: [PullRequestID: RowState],
        outcomes: [PullRequestID: PullRequestClosure]
    ) -> [NotificationEvent] {
        var events: [NotificationEvent] = []
        for (id, old) in before where after[id] == nil {
            guard let closure = outcomes[id], !closure.byViewer else { continue }
            switch closure.outcome {
            case .merged: events.append(event(.merged, "Merged", old))
            case .closed: events.append(event(.closed, "Closed without merging", old))
            case .open, .unknown: break
            }
        }
        return events
    }

    /// One event per stack that became complete.
    private static func stackEvents(
        before: [PullRequestID: RowState],
        after: [PullRequestID: RowState]
    ) -> [NotificationEvent] {
        let completeBefore = Set(before.values.filter(\.stackComplete).compactMap(\.stackKey))
        var seen: Set<String> = []
        var events: [NotificationEvent] = []
        for state in after.values.sorted(by: { $0.id.number < $1.id.number }) {
            guard state.stackComplete, let key = state.stackKey, !completeBefore.contains(key) else { continue }
            guard seen.insert(key).inserted else { continue }
            let members = after.values.filter { $0.stackKey == key }.sorted { $0.id.number < $1.id.number }
            guard let bottom = members.first else { continue }
            let numbers = members.map { "#\($0.id.number)" }.joined(separator: ", ")
            events.append(
                NotificationEvent(
                    kind: .stackReady,
                    title: "Stack ready",
                    body: "\(members.count) pull requests in \(bottom.id.repositoryName): \(numbers)",
                    url: bottom.url,
                    identifier: "stackReady:\(key)"
                )
            )
        }
        return events
    }
}

/// Persists the row states from the last refresh, so notifications survive a relaunch.
public struct RowStateStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `~/Library/Application Support/Marge/row-states.json`.
    public static func `default`(bundleName: String = "Marge") -> RowStateStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return RowStateStore(fileURL: base.appending(path: bundleName).appending(path: "row-states.json"))
    }

    public func load() -> [PullRequestID: RowState] {
        guard let data = try? Data(contentsOf: fileURL),
            let states = try? JSONDecoder().decode([RowState].self, from: data)
        else { return [:] }
        return Dictionary(states.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func save(_ states: [PullRequestID: RowState]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let sorted = states.values.sorted {
            ($0.id.repositoryName, $0.id.number) < ($1.id.repositoryName, $1.id.number)
        }
        try encoder.encode(sorted).write(to: fileURL, options: .atomic)
    }
}
