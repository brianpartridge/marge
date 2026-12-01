import Foundation

/// How the list groups its pull requests.
public enum ListGrouping: String, Sendable, Codable, CaseIterable {
    /// One group per `ListSection`, most urgent first.
    case status
    /// One group per repository, by name.
    case repository

    public var title: String {
        switch self {
        case .status: "Status"
        case .repository: "Repository"
        }
    }
}

/// One headed group of rows in the list.
public struct ListGroup: Identifiable, Sendable, Equatable {
    /// Stable across refreshes. The collapsed state is stored by this value.
    public let id: String
    public let title: String
    public let pullRequests: [PullRequest]

    public init(id: String, title: String, pullRequests: [PullRequest]) {
        self.id = id
        self.title = title
        self.pullRequests = pullRequests
    }

    /// The identifier of a status group.
    public static func id(for section: ListSection) -> String { "status.\(section.rawValue)" }

    /// The identifier of a repository group.
    public static func id(forRepository name: String) -> String { "repository.\(name)" }

    /// The identifier of the merge queues block.
    public static let mergeQueuesID = "block.mergeQueues"

    /// The identifier of the CI fleet block.
    public static let fleetID = "block.fleet"
}

extension ListGrouping {
    /// Splits the pull requests into groups. A group is never empty.
    ///
    /// By status, the groups follow the `ListSection` order. Inside a group the most
    /// urgent phase is first, then the repository name, then the number.
    ///
    /// By repository, the groups follow the repository name, without regard to case.
    /// Inside a group the section is first, then the most urgent phase, then the number.
    public func groups(of pullRequests: [PullRequest], phase: (PullRequest) -> Phase) -> [ListGroup] {
        let rows = pullRequests.map { pr -> Row in
            let phase = phase(pr)
            return Row(pr: pr, phase: phase, section: ListSection.of(pr, phase: phase))
        }
        switch self {
        case .status:
            return ListSection.allCases.compactMap { section in
                let members = rows.filter { $0.section == section }.sorted { lhs, rhs in
                    if lhs.phase != rhs.phase { return lhs.phase > rhs.phase }
                    if lhs.pr.id.repositoryName != rhs.pr.id.repositoryName {
                        return lhs.pr.id.repositoryName < rhs.pr.id.repositoryName
                    }
                    return lhs.pr.id.number < rhs.pr.id.number
                }
                guard !members.isEmpty else { return nil }
                return ListGroup(id: ListGroup.id(for: section), title: section.title, pullRequests: members.map(\.pr))
            }
        case .repository:
            let names = Set(rows.map(\.pr.id.repositoryName)).sorted { lhs, rhs in
                let order = lhs.caseInsensitiveCompare(rhs)
                return order == .orderedSame ? lhs < rhs : order == .orderedAscending
            }
            return names.map { name in
                let members = rows.filter { $0.pr.id.repositoryName == name }.sorted { lhs, rhs in
                    if lhs.section != rhs.section { return lhs.section < rhs.section }
                    if lhs.phase != rhs.phase { return lhs.phase > rhs.phase }
                    return lhs.pr.id.number < rhs.pr.id.number
                }
                return ListGroup(id: ListGroup.id(forRepository: name), title: name, pullRequests: members.map(\.pr))
            }
        }
    }

    private struct Row {
        let pr: PullRequest
        let phase: Phase
        let section: ListSection
    }
}
