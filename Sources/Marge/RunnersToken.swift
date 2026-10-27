import Foundation
import MargeCore
import Security

/// The optional read-only token for GitHub's runner list, kept in the login keychain.
///
/// `gh auth token` gives a classic token, and the organization runner list needs
/// `admin:org` on such a token. A fine-grained token with read access to the
/// organization's self-hosted runners works without admin rights. Marge uses it for
/// the runner list only. `MARGE_RUNNERS_TOKEN` overrides the keychain for a run.
/// A token saved by an earlier build in a file moves into the keychain on first use.
@MainActor
enum RunnersTokenStore {
    static let item = KeychainItem(
        service: "com.brianpartridge.MargeApp", account: "github-runners-token", label: "Marge GitHub runners token")

    /// What went wrong with the keychain on the last load or save, for the fleet status.
    private(set) static var lastProblem: String?

    /// Where builds before the keychain kept the token.
    static var legacyFileURL: URL {
        let manager = FileManager.default
        let fallback = manager.homeDirectoryForCurrentUser.appending(path: "Library/Application Support")
        let base = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fallback
        return base.appending(path: "Marge/runners-token")
    }

    /// The token from the environment or the keychain, or nil when there is none.
    ///
    /// Sample runs never touch the keychain, so renders and probes do not prompt. The
    /// keychain call runs off the main thread, because a prompt blocks until answered.
    static func load() async -> String? {
        if let override = ProcessInfo.processInfo.environment["MARGE_RUNNERS_TOKEN"] {
            return override.isEmpty ? nil : override
        }
        guard !AppModel.wantsSample else { return nil }
        lastProblem = nil
        let item = item
        do {
            if let token = try await offMain({ try item.read() }), !token.isEmpty {
                return token
            }
        } catch {
            lastProblem = "Runners token: \(error.localizedDescription)"
            MenuDebug.log(lastProblem ?? "")
            return nil
        }
        return await migrateLegacyFile()
    }

    /// Stores the token in the keychain. An empty token removes it.
    static func save(_ token: String) async {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        lastProblem = nil
        let item = item
        let legacy = legacyFileURL
        do {
            try await offMain {
                if trimmed.isEmpty {
                    try item.delete()
                } else {
                    try item.write(trimmed)
                }
                try? FileManager.default.removeItem(at: legacy)
            }
        } catch {
            lastProblem = "Runners token: \(error.localizedDescription)"
            MenuDebug.log(lastProblem ?? "")
        }
    }

    /// Moves a token from the old file into the keychain, then removes the file.
    private static func migrateLegacyFile() async -> String? {
        let legacy = legacyFileURL
        guard let data = try? Data(contentsOf: legacy) else { return nil }
        let token = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            try? FileManager.default.removeItem(at: legacy)
            return nil
        }
        let item = item
        do {
            try await offMain {
                try item.write(token)
                try FileManager.default.removeItem(at: legacy)
            }
            MenuDebug.log("runners token moved from the file into the keychain")
        } catch {
            lastProblem = "Runners token stays in the file: \(error.localizedDescription)"
            MenuDebug.log(lastProblem ?? "")
        }
        return token
    }

    /// Runs keychain work on a background thread.
    private static func offMain<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await Task.detached(priority: .utility) { try work() }.value
    }

    /// Stops keychain prompts for a run without a terminal, such as a scripted `--dump`.
    static func disablePromptsWhenHeadless() {
        guard isatty(STDIN_FILENO) == 0 else { return }
        SecKeychainSetUserInteractionAllowed(false)
    }
}
