import Foundation

/// Thin HTTP layer over the GitHub GraphQL and REST APIs.
///
/// REST GETs use `ETag` conditional requests. A `304 Not Modified` reply costs no
/// rate limit and returns the cached body.
public actor GitHubAPI {
    public static let graphQLURL = URL(string: "https://api.github.com/graphql")!
    public static let restBaseURL = URL(string: "https://api.github.com")!
    public static let userAgent = "Marge/0.1 (+https://github.com/brianpartridge/marge)"

    private let tokenProvider: any TokenProvider
    private let session: URLSession
    private var cachedToken: String?
    private var etagCache: [URL: (etag: String, body: Data)] = [:]
    /// The GraphQL budget, from the last query's `rateLimit` field.
    public private(set) var lastRateLimit: RateLimit?
    /// The REST budget, from the last REST reply's headers. GitHub counts the two apart.
    public private(set) var lastRESTRateLimit: RateLimit?

    public init(tokenProvider: any TokenProvider, session: URLSession = .shared) {
        self.tokenProvider = tokenProvider
        self.session = session
    }

    private struct GraphQLRequest: Encodable {
        let query: String
        let variables: [String: JSONValue]
    }

    private struct GraphQLEnvelope<Data: Decodable>: Decodable {
        struct GraphQLError: Decodable {
            let message: String
        }

        let data: Data?
        let errors: [GraphQLError]?
    }

    /// Runs one GraphQL query. `Data` must decode the `data` object, including `rateLimit`.
    public func graphQL<Data: Decodable & RateLimited>(
        _ query: String,
        variables: [String: JSONValue] = [:],
        as type: Data.Type = Data.self
    ) async throws -> Data {
        var request = try await makeRequest(url: Self.graphQLURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(GraphQLRequest(query: query, variables: variables))

        let (data, response) = try await send(request)
        if response.statusCode == 401 {
            cachedToken = nil
        }
        guard (200..<300).contains(response.statusCode) else {
            throw GitHubError.http(status: response.statusCode, body: String(decoding: data, as: UTF8.self))
        }

        let envelope: GraphQLEnvelope<Data>
        do {
            envelope = try Self.decoder.decode(GraphQLEnvelope<Data>.self, from: data)
        } catch {
            throw GitHubError.decoding(String(describing: error))
        }
        if let errors = envelope.errors, !errors.isEmpty, envelope.data == nil {
            throw GitHubError.graphQL(errors.map(\.message))
        }
        guard let payload = envelope.data else {
            throw GitHubError.decoding("GraphQL reply has no data.")
        }
        if let rateLimit = payload.rateLimit {
            lastRateLimit = rateLimit
        }
        return payload
    }

    /// Runs one REST GET with an `ETag` conditional request.
    public func rest<Value: Decodable>(path: String, query: [URLQueryItem] = [], as type: Value.Type = Value.self)
        async throws
        -> Value
    {
        var components = URLComponents(url: Self.restBaseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query
        }
        let url = components.url!
        var request = try await makeRequest(url: url)
        if let cached = etagCache[url] {
            request.setValue(cached.etag, forHTTPHeaderField: "If-None-Match")
        }

        let (data, response) = try await send(request)
        if response.statusCode == 304, let cached = etagCache[url] {
            return try decode(cached.body)
        }
        if response.statusCode == 401 {
            cachedToken = nil
        }
        guard (200..<300).contains(response.statusCode) else {
            throw GitHubError.http(status: response.statusCode, body: String(decoding: data, as: UTF8.self))
        }
        if let etag = response.value(forHTTPHeaderField: "ETag") {
            etagCache[url] = (etag, data)
        }
        recordRateLimit(from: response)
        return try decode(data)
    }

    /// The reply to a conditional GET keyed on `Last-Modified`.
    public struct ConditionalReply: Sendable {
        /// Nil on 304 Not Modified.
        public let data: Data?
        public let lastModified: String?
        /// Seconds GitHub asks between polls, from `X-Poll-Interval`.
        public let pollInterval: Int?
    }

    /// Runs one REST GET with `If-Modified-Since`. A 304 costs no rate limit.
    public func conditionalGet(
        path: String,
        query: [URLQueryItem] = [],
        ifModifiedSince: String?
    ) async throws -> ConditionalReply {
        var components = URLComponents(url: Self.restBaseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query
        }
        var request = try await makeRequest(url: components.url!)
        if let ifModifiedSince {
            request.setValue(ifModifiedSince, forHTTPHeaderField: "If-Modified-Since")
        }
        let (data, response) = try await send(request)
        let lastModified = response.value(forHTTPHeaderField: "Last-Modified")
        let pollInterval = response.value(forHTTPHeaderField: "X-Poll-Interval").flatMap(Int.init)
        if response.statusCode == 304 {
            return ConditionalReply(data: nil, lastModified: ifModifiedSince, pollInterval: pollInterval)
        }
        if response.statusCode == 401 {
            cachedToken = nil
        }
        guard (200..<300).contains(response.statusCode) else {
            throw GitHubError.http(status: response.statusCode, body: String(decoding: data, as: UTF8.self))
        }
        recordRateLimit(from: response)
        return ConditionalReply(data: data, lastModified: lastModified, pollInterval: pollInterval)
    }

    private func recordRateLimit(from response: HTTPURLResponse) {
        if let remaining = response.value(forHTTPHeaderField: "X-RateLimit-Remaining").flatMap(Int.init),
            let limit = response.value(forHTTPHeaderField: "X-RateLimit-Limit").flatMap(Int.init),
            let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(TimeInterval.init)
        {
            lastRESTRateLimit = RateLimit(
                cost: 1, remaining: remaining, limit: limit, resetAt: Date(timeIntervalSince1970: reset))
        }
    }

    private func decode<Value: Decodable>(_ data: Data) throws -> Value {
        do {
            return try Self.decoder.decode(Value.self, from: data)
        } catch {
            throw GitHubError.decoding(String(describing: error))
        }
    }

    private func makeRequest(url: URL) async throws -> URLRequest {
        let token: String
        if let cachedToken {
            token = cachedToken
        } else {
            token = try await tokenProvider.token()
            cachedToken = token
        }
        var request = URLRequest(url: url)
        // Marge does its own conditional requests. URLSession's cache would otherwise
        // revalidate on its own and hide 304 replies behind a cached 200.
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GitHubError.decoding("Not an HTTP response.")
        }
        return (data, http)
    }

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

/// A GraphQL `data` payload that carries the `rateLimit` field.
public protocol RateLimited {
    var rateLimit: RateLimit? { get }
}
