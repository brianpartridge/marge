import Foundation

extension GraphQL {
    // MARK: - Outcome lookup

    /// One alias per pull request, reading only `state` and `merged`.
    public static func outcomeQuery(for ids: [PullRequestID]) -> String {
        let selections = ids.enumerated().map { index, id in
            """
              pr\(index): repository(owner: \(quote(id.owner)), name: \(quote(id.repository))) {
                pullRequest(number: \(id.number)) {
                  state merged
                  mergedBy { login }
                  timelineItems(last: 1, itemTypes: [CLOSED_EVENT]) { nodes { ... on ClosedEvent { actor { login } } } }
                }
              }
            """
        }
        return """
            query MargeOutcome {
            \(selections.joined(separator: "\n"))
              viewer { login }
              rateLimit { cost remaining limit resetAt }
            }
            """
    }

    public struct OutcomeReply: Decodable, RateLimited, Sendable {
        public struct State: Decodable, Sendable {
            public struct Actor: Decodable, Sendable {
                public let login: String?
            }

            public struct Timeline: Decodable, Sendable {
                public struct Node: Decodable, Sendable {
                    public let actor: Actor?
                }

                public let nodes: [Node]
            }

            public let state: String
            public let merged: Bool
            public let mergedBy: Actor?
            public let timelineItems: Timeline?

            /// Who merged or closed the pull request, when GitHub knows.
            public var actorLogin: String? {
                mergedBy?.login ?? timelineItems?.nodes.last?.actor?.login
            }
        }

        public struct Viewer: Decodable, Sendable {
            public let login: String
        }

        /// Keyed by alias, `pr0`, `pr1`, ...
        public let states: [String: State]
        public let viewer: Viewer?
        public let rateLimit: RateLimit?

        private struct DynamicKey: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        private struct Wrapper: Decodable {
            let pullRequest: State?
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: DynamicKey.self)
            var states: [String: State] = [:]
            var rateLimit: RateLimit?
            var viewer: Viewer?
            for key in container.allKeys {
                if key.stringValue == "rateLimit" {
                    rateLimit = try container.decodeIfPresent(RateLimit.self, forKey: key)
                } else if key.stringValue == "viewer" {
                    viewer = try container.decodeIfPresent(Viewer.self, forKey: key)
                } else if let wrapper = try container.decodeIfPresent(Wrapper.self, forKey: key),
                    let state = wrapper.pullRequest
                {
                    states[key.stringValue] = state
                }
            }
            self.states = states
            self.viewer = viewer
            self.rateLimit = rateLimit
        }
    }
}
