import Foundation

/// The optional read-only token for GitHub's runner list, kept in a file only the owner can read.
///
/// `gh auth token` gives a classic token, and the organization runner list needs
/// `admin:org` on such a token. A fine-grained token with read access to the
/// organization's self-hosted runners works without admin rights. Marge uses it for
/// the runner list only. `MARGE_RUNNERS_TOKEN` overrides the file for a run.
enum RunnersTokenStore {
    static var fileURL: URL {
        let manager = FileManager.default
        let fallback = manager.homeDirectoryForCurrentUser.appending(path: "Library/Application Support")
        let base = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fallback
        return base.appending(path: "Marge/runners-token")
    }

    /// The token from the environment or the file, or nil when there is none.
    static func load() -> String? {
        if let override = ProcessInfo.processInfo.environment["MARGE_RUNNERS_TOKEN"] {
            return override.isEmpty ? nil : override
        }
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let token = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    /// Writes the token with owner-only permissions. An empty token removes the file.
    static func save(_ token: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = fileURL
        guard !trimmed.isEmpty else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(
            atPath: url.path, contents: Data(trimmed.utf8), attributes: [.posixPermissions: 0o600])
    }
}
