import Foundation

/// A ticket or issue named in a pull request title, with a link to open it.
public struct IssueReference: Hashable, Sendable, Codable, Identifiable {
    public let key: String
    public let url: URL

    public init(key: String, url: URL) {
        self.key = key
        self.url = url
    }

    public var id: String { key }
}

/// Finds ticket keys such as `SILO-1707` and issue numbers such as `#123` in a title.
///
/// A ticket key links to Linear. The exact link comes from the pull request body
/// when it names the key, else from the workspace of any Linear link in the body,
/// else from the configured workspace. A key with no way to build a link is dropped.
public enum IssueReferences {
    public static func find(
        inTitle title: String,
        body: String?,
        repository: String,
        linearWorkspace: String? = nil
    ) -> [IssueReference] {
        var result: [IssueReference] = []
        var seen: Set<String> = []

        let bodyLinks = linearLinks(in: body ?? "")
        let workspace = linearWorkspace.flatMap { $0.isEmpty ? nil : $0 } ?? bodyLinks.values.first?.workspace

        let keyPattern = /\b([A-Z][A-Z0-9]{1,9}-\d+)\b/
        for match in title.matches(of: keyPattern) {
            let key = String(match.1)
            guard seen.insert(key).inserted else { continue }
            if let link = bodyLinks[key] {
                result.append(IssueReference(key: key, url: link.url))
            } else if let workspace, let url = URL(string: "https://linear.app/\(workspace)/issue/\(key)") {
                result.append(IssueReference(key: key, url: url))
            }
        }

        // `#12` counts only at the start or after a space or bracket, so `v1.2#3` and
        // `owner/repo#12` do not.
        let numberPattern = /#(\d+)\b/
        for match in title.matches(of: numberPattern) {
            if match.range.lowerBound > title.startIndex {
                let before = title[title.index(before: match.range.lowerBound)]
                guard before.isWhitespace || "([".contains(before) else { continue }
            }
            let key = "#\(match.1)"
            guard seen.insert(key).inserted else { continue }
            if let url = URL(string: "https://github.com/\(repository)/issues/\(match.1)") {
                result.append(IssueReference(key: key, url: url))
            }
        }
        return result
    }

    private struct LinearLink {
        let workspace: String
        let url: URL
    }

    /// Linear issue links in a body, keyed by ticket key.
    private static func linearLinks(in body: String) -> [String: LinearLink] {
        var links: [String: LinearLink] = [:]
        let linearLinkPattern = /https:\/\/linear\.app\/([A-Za-z0-9._-]+)\/issue\/([A-Z][A-Z0-9]{1,9}-\d+)/
        for match in body.matches(of: linearLinkPattern) {
            let key = String(match.2)
            guard links[key] == nil, let url = URL(string: String(match.0)) else { continue }
            links[key] = LinearLink(workspace: String(match.1), url: url)
        }
        return links
    }
}
