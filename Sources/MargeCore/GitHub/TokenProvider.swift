import Foundation

/// Supplies a GitHub token for API calls.
public protocol TokenProvider: Sendable {
    func token() async throws -> String
}

/// A fixed token. Useful for tests and for a token pasted into Settings.
public struct StaticTokenProvider: TokenProvider {
    private let value: String

    public init(_ value: String) {
        self.value = value
    }

    public func token() async throws -> String {
        guard !value.isEmpty else { throw GitHubError.noToken("The token is empty.") }
        return value
    }
}

/// Reads the token from the GitHub CLI with `gh auth token`.
///
/// A bundled app launched from Finder has a minimal `PATH`, so this looks in the
/// common install locations and falls back to the login shell.
public struct GitHubCLITokenProvider: TokenProvider {
    /// An explicit path to the `gh` binary. Nil searches the usual places.
    public var explicitPath: String?

    public init(explicitPath: String? = nil) {
        self.explicitPath = explicitPath
    }

    public func token() async throws -> String {
        let path = try await locateGH()
        let output = try await run(path, arguments: ["auth", "token"])
        let token = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            throw GitHubError.noToken("`gh auth token` returned nothing. Run `gh auth login`.")
        }
        return token
    }

    public static let candidatePaths: [String] = [
        "/opt/homebrew/bin/gh",
        "/usr/local/bin/gh",
        "/opt/local/bin/gh",
        "~/.local/share/mise/shims/gh",
        "~/.nix-profile/bin/gh",
    ].map { NSString(string: $0).expandingTildeInPath }

    private func locateGH() async throws -> String {
        if let explicitPath, !explicitPath.isEmpty {
            guard FileManager.default.isExecutableFile(atPath: explicitPath) else {
                throw GitHubError.noToken("No executable at \(explicitPath).")
            }
            return explicitPath
        }
        if let found = Self.candidatePaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return found
        }
        let fromShell = try? await run("/bin/zsh", arguments: ["-lc", "command -v gh"])
        let trimmed = fromShell?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, FileManager.default.isExecutableFile(atPath: trimmed) else {
            throw GitHubError.noToken("Cannot find `gh`. Install the GitHub CLI or set its path in Settings.")
        }
        return trimmed
    }

    private func run(_ executable: String, arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr
            process.terminationHandler = { process in
                let output = String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let errors = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                if process.terminationStatus == 0 {
                    continuation.resume(returning: output)
                } else {
                    let message = errors.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(
                        throwing: GitHubError.noToken(message.isEmpty ? "`\(executable)` failed." : message))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: GitHubError.noToken(error.localizedDescription))
            }
        }
    }
}
