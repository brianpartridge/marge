import Foundation

/// Persists which head commit the owner has self-reviewed for each pull request.
///
/// Stored as a JSON dictionary keyed by `owner/repo#number` with the head SHA as value.
public struct ReviewedHeadsStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `~/Library/Application Support/Marge/reviewed-heads.json`.
    public static func `default`(bundleName: String = "Marge") -> ReviewedHeadsStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return ReviewedHeadsStore(fileURL: base.appending(path: bundleName).appending(path: "reviewed-heads.json"))
    }

    public func load() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    public func save(_ marks: [String: String]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(marks).write(to: fileURL, options: .atomic)
    }
}
