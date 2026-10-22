import Foundation

extension GraphQL {
    // MARK: - Merge queues

    /// One alias per repository, reading the default branch's merge queue. The whole
    /// query costs one point for a handful of repositories.
    public static func queuesQuery(for repositories: [String]) -> String {
        let selections = repositories.enumerated().compactMap { index, name -> String? in
            let parts = name.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            return """
                  repo\(index): repository(owner: \(quote(parts[0])), name: \(quote(parts[1]))) {
                    nameWithOwner
                    defaultBranchRef { name }
                    mergeQueue {
                      url
                      entries(first: 30) { nodes {
                        position state enqueuedAt estimatedTimeToMerge
                        pullRequest { number title url author { login } }
                      } }
                    }
                  }
                """
        }
        return """
            query MargeQueues {
            \(selections.joined(separator: "\n"))
              viewer { login }
              rateLimit { cost remaining limit resetAt }
            }
            """
    }

    public struct QueueEntry: Decodable, Sendable {
        public struct PullRequest: Decodable, Sendable {
            public struct Actor: Decodable, Sendable {
                public let login: String
            }

            public let number: Int
            public let title: String
            public let url: URL
            public let author: Actor?
        }

        public let position: Int
        public let state: String
        public let enqueuedAt: Date
        public let estimatedTimeToMerge: Int?
        public let pullRequest: PullRequest?
    }

    public struct QueuesReply: Decodable, RateLimited, Sendable {
        public struct Repository: Decodable, Sendable {
            public struct Ref: Decodable, Sendable {
                public let name: String
            }

            public struct Queue: Decodable, Sendable {
                public struct Entries: Decodable, Sendable {
                    public let nodes: [QueueEntry]
                }

                public let url: URL
                public let entries: Entries
            }

            public let nameWithOwner: String
            public let defaultBranchRef: Ref?
            public let mergeQueue: Queue?
        }

        public struct Viewer: Decodable, Sendable {
            public let login: String
        }

        /// Keyed by alias, `repo0`, `repo1`, ...
        public let repositories: [String: Repository]
        public let viewer: Viewer?
        public let rateLimit: RateLimit?

        private struct DynamicKey: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: DynamicKey.self)
            var repositories: [String: Repository] = [:]
            var rateLimit: RateLimit?
            var viewer: Viewer?
            for key in container.allKeys {
                if key.stringValue == "rateLimit" {
                    rateLimit = try container.decodeIfPresent(RateLimit.self, forKey: key)
                } else if key.stringValue == "viewer" {
                    viewer = try container.decodeIfPresent(Viewer.self, forKey: key)
                } else if let repository = try container.decodeIfPresent(Repository.self, forKey: key) {
                    repositories[key.stringValue] = repository
                }
            }
            self.repositories = repositories
            self.viewer = viewer
            self.rateLimit = rateLimit
        }

        /// The queues that exist, in alias order, with the viewer's entries marked.
        public var queues: [RepositoryMergeQueue] {
            repositories.keys.sorted { lhs, rhs in
                (Int(lhs.dropFirst(4)) ?? 0) < (Int(rhs.dropFirst(4)) ?? 0)
            }
            .compactMap { key -> RepositoryMergeQueue? in
                guard let repository = repositories[key], let queue = repository.mergeQueue else { return nil }
                let entries = queue.entries.nodes.compactMap { node -> MergeQueueEntryInfo? in
                    guard let pr = node.pullRequest else { return nil }
                    let author = pr.author?.login ?? "ghost"
                    return MergeQueueEntryInfo(
                        number: pr.number,
                        title: pr.title,
                        author: author,
                        position: node.position,
                        state: PullRequestAssembler.mergeQueueState(node.state),
                        enqueuedAt: node.enqueuedAt,
                        estimatedTimeToMerge: node.estimatedTimeToMerge.map(TimeInterval.init),
                        isOwn: viewer?.login == author,
                        url: pr.url
                    )
                }
                return RepositoryMergeQueue(
                    repositoryName: repository.nameWithOwner,
                    branch: repository.defaultBranchRef?.name ?? "main",
                    url: queue.url,
                    entries: entries
                )
            }
        }
    }
}
