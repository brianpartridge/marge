import Foundation

public enum GitHubError: Error, LocalizedError, Sendable, Equatable {
    case noToken(String)
    case http(status: Int, body: String)
    case graphQL([String])
    case decoding(String)

    public var errorDescription: String? {
        switch self {
        case .noToken(let message): "GitHub token: \(message)"
        case .http(let status, let body): "GitHub HTTP \(status): \(body.prefix(200))"
        case .graphQL(let messages): "GitHub GraphQL: \(messages.joined(separator: "; "))"
        case .decoding(let message): "GitHub response: \(message)"
        }
    }
}
