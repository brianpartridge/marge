import Foundation

/// GraphQL query text and the structs that decode their replies.
public enum GraphQL {
    // MARK: - List tier

    /// One search page with scalar fields only. Costs about one point.
    public static let listQuery = """
        query MargeList($query: String!, $first: Int!, $after: String) {
          search(query: $query, type: ISSUE, first: $first, after: $after) {
            issueCount
            pageInfo { hasNextPage endCursor }
            nodes {
              ... on PullRequest {
                id number title url isDraft updatedAt headRefOid baseRefName headRefName
                reviewDecision mergeable mergeStateStatus additions deletions
                author { login }
                repository { nameWithOwner }
                autoMergeRequest { enabledAt }
                mergeQueueEntry { position state }
                commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
              }
            }
          }
          rateLimit { cost remaining limit resetAt }
        }
        """

    public struct ListReply: Decodable, RateLimited, Sendable {
        public struct Search: Decodable, Sendable {
            public struct PageInfo: Decodable, Sendable {
                public let hasNextPage: Bool
                public let endCursor: String?
            }

            public let issueCount: Int
            public let pageInfo: PageInfo
            public let nodes: [ListNode]
        }

        public let search: Search
        public let rateLimit: RateLimit?
    }

    public struct ListNode: Decodable, Sendable, Hashable {
        public struct Actor: Decodable, Sendable, Hashable {
            public let login: String
        }

        public struct Repository: Decodable, Sendable, Hashable {
            public let nameWithOwner: String
        }

        public struct QueueEntry: Decodable, Sendable, Hashable {
            public let position: Int
            public let state: String
        }

        public struct AutoMerge: Decodable, Sendable, Hashable {
            public let enabledAt: Date?
        }

        public let id: String
        public let number: Int
        public let title: String
        public let url: URL
        public let isDraft: Bool
        public let updatedAt: Date
        public let headRefOid: String
        public let baseRefName: String
        public let headRefName: String
        public let reviewDecision: String?
        public let mergeable: String
        public let mergeStateStatus: String
        public let additions: Int?
        public let deletions: Int?
        public let author: Actor?
        public let repository: Repository
        public let autoMergeRequest: AutoMerge?
        public let mergeQueueEntry: QueueEntry?
        public let commits: Commits<RollupOnly>

        /// Changes whenever anything Marge shows could have changed.
        public var fingerprint: String {
            [
                headRefOid, ISO8601DateFormatter().string(from: updatedAt), reviewDecision ?? "-", mergeable,
                mergeStateStatus, autoMergeRequest == nil ? "0" : "1", commits.rollupState ?? "-", isDraft ? "d" : "r",
                mergeQueueEntry.map { "q\($0.position)\($0.state)" } ?? "-",
            ].joined(separator: "|")
        }

        /// Nil when the reply leaves out either count.
        public var diffStat: DiffStat? {
            guard let additions, let deletions else { return nil }
            return DiffStat(additions: additions, deletions: deletions)
        }

        public var prID: PullRequestID? {
            let parts = repository.nameWithOwner.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            return PullRequestID(owner: parts[0], repository: parts[1], number: number)
        }
    }

    public struct Commits<Commit: Decodable & Sendable & Hashable>: Decodable, Sendable, Hashable {
        public struct Node: Decodable, Sendable, Hashable {
            public let commit: Commit
        }

        public let nodes: [Node]

        public var rollupState: String? {
            (nodes.first?.commit as? RollupOnly)?.statusCheckRollup?.state
        }
    }

    public struct RollupOnly: Decodable, Sendable, Hashable {
        public struct Rollup: Decodable, Sendable, Hashable {
            public let state: String
        }

        public let statusCheckRollup: Rollup?
    }

    // MARK: - Detail tier

    static func quote(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    /// Decodes the aliased reply. Alias keys map to `{ pullRequest: ... }`; `rateLimit` sits beside them.
    public struct DetailReply: Decodable, RateLimited, Sendable {
        public let pullRequests: [DetailNode]
        public let rateLimit: RateLimit?

        private struct DynamicKey: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        private struct Wrapper: Decodable {
            let pullRequest: DetailNode?
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: DynamicKey.self)
            var nodes: [DetailNode] = []
            var rateLimit: RateLimit?
            for key in container.allKeys.sorted(by: { $0.stringValue < $1.stringValue }) {
                if key.stringValue == "rateLimit" {
                    rateLimit = try container.decodeIfPresent(RateLimit.self, forKey: key)
                } else if let wrapper = try container.decodeIfPresent(Wrapper.self, forKey: key),
                    let node = wrapper.pullRequest
                {
                    nodes.append(node)
                }
            }
            self.pullRequests = nodes
            self.rateLimit = rateLimit
        }
    }

    public struct DetailNode: Decodable, Sendable, Hashable {
        public struct Actor: Decodable, Sendable, Hashable {
            public let typename: String?
            public let login: String?
            public let slug: String?

            enum CodingKeys: String, CodingKey {
                case typename = "__typename"
                case login
                case slug
            }
        }

        public struct ReviewRequest: Decodable, Sendable, Hashable {
            public let requestedReviewer: Actor?
        }

        public struct Review: Decodable, Sendable, Hashable {
            public struct Commit: Decodable, Sendable, Hashable {
                public let oid: String
            }

            public let id: String?
            public let author: Actor?
            public let state: String
            public let submittedAt: Date?
            public let commit: Commit?
            public let body: String?
        }

        public struct Thread: Decodable, Sendable, Hashable {
            public struct Comment: Decodable, Sendable, Hashable {
                public struct ReviewRef: Decodable, Sendable, Hashable {
                    public let id: String
                }

                public let author: Actor?
                /// The review the thread's first comment belongs to.
                public let pullRequestReview: ReviewRef?
            }

            public struct Comments: Decodable, Sendable, Hashable {
                public let nodes: [Comment]
            }

            public let isResolved: Bool
            public let isOutdated: Bool
            public let comments: Comments
        }

        public struct Threads: Decodable, Sendable, Hashable {
            public let totalCount: Int
            public let nodes: [Thread]
        }

        public struct Context: Decodable, Sendable, Hashable {
            public let typename: String
            public let name: String?
            public let status: String?
            public let conclusion: String?
            public let context: String?
            public let state: String?
            public let isRequired: Bool?
            /// ISO 8601 text. A check run has `startedAt`. A status context has `createdAt`.
            public let startedAt: String?
            public let createdAt: String?
            public let checkSuite: CheckSuite?

            public struct Workflow: Decodable, Sendable, Hashable {
                public let name: String?
            }

            public struct WorkflowRun: Decodable, Sendable, Hashable {
                public let event: String?
                public let workflow: Workflow?
            }

            public struct CheckSuite: Decodable, Sendable, Hashable {
                public let workflowRun: WorkflowRun?
            }

            enum CodingKeys: String, CodingKey {
                case typename = "__typename"
                case name
                case status
                case conclusion
                case context
                case state
                case isRequired
                case startedAt
                case createdAt
                case checkSuite
            }

            public var displayName: String { name ?? context ?? "check" }

            /// Identifies one check across its runs. A later run of the same job in the same
            /// workflow for the same event replaces the earlier run, as on the GitHub web page.
            public var supersedeKey: String {
                if typename == "StatusContext" { return "status/\(context ?? "")" }
                let run = checkSuite?.workflowRun
                return "run/\(name ?? "")/\(run?.workflow?.name ?? "")/\(run?.event ?? "")"
            }

            /// The time that orders the runs of one check.
            public var orderTime: String? { startedAt ?? createdAt }
        }

        public struct RollupWithContexts: Decodable, Sendable, Hashable {
            public struct Rollup: Decodable, Sendable, Hashable {
                public struct Contexts: Decodable, Sendable, Hashable {
                    public let nodes: [Context]
                }

                public let state: String
                public let contexts: Contexts
            }

            public let statusCheckRollup: Rollup?
        }

        public struct AuthorOnly: Decodable, Sendable, Hashable {
            public struct Author: Decodable, Sendable, Hashable {
                public let email: String?
            }

            public let author: Author?
        }

        public struct Nodes<Element: Decodable & Sendable & Hashable>: Decodable, Sendable, Hashable {
            public let nodes: [Element]
        }

        public let id: String
        public let number: Int
        public let headRefOid: String
        public let body: String?
        public let reviewRequests: Nodes<ReviewRequest>
        public let latestReviews: Nodes<Review>
        public let reviews: Nodes<Review>
        public let reviewThreads: Threads
        public let commits: Commits<RollupWithContexts>
        public let authors: Commits<AuthorOnly>
    }
}
