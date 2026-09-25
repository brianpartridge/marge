import Foundation

extension GraphQL {
    // MARK: - Outcome lookup

    /// One alias per pull request, reading only `state` and `merged`.
    public static func outcomeQuery(for ids: [PullRequestID]) -> String {
        let selections = ids.enumerated().map { index, id in
            """
              pr\(index): repository(owner: \(quote(id.owner)), name: \(quote(id.repository))) {
                pullRequest(number: \(id.number)) { state merged }
              }
            """
        }
        return """
            query MargeOutcome {
            \(selections.joined(separator: "\n"))
              rateLimit { cost remaining limit resetAt }
            }
            """
    }

    public struct OutcomeReply: Decodable, RateLimited, Sendable {
        public struct State: Decodable, Sendable {
            public let state: String
            public let merged: Bool
        }

        /// Keyed by alias, `pr0`, `pr1`, ...
        public let states: [String: State]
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
            for key in container.allKeys {
                if key.stringValue == "rateLimit" {
                    rateLimit = try container.decodeIfPresent(RateLimit.self, forKey: key)
                } else if let wrapper = try container.decodeIfPresent(Wrapper.self, forKey: key),
                    let state = wrapper.pullRequest
                {
                    states[key.stringValue] = state
                }
            }
            self.states = states
            self.rateLimit = rateLimit
        }
    }
}
