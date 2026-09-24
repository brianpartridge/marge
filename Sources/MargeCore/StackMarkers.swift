import Foundation

/// Finds the footer that stack tools append to a pull request body.
public enum StackMarkers {
    /// Substrings that identify an official stack tool. Matching is case-insensitive.
    public static let officialMarkers: [String] = [
        // `gh stack submit` appends:
        // <sub>Stack created with <a href="https://github.com/github/gh-stack">GitHub Stacks CLI</a> ...</sub>
        "github.com/github/gh-stack",
        "GitHub Stacks CLI",
        // Graphite appends a footer that links to graphite.dev.
        "graphite.dev",
    ]

    public static func isOfficial(body: String?) -> Bool {
        guard let body, !body.isEmpty else { return false }
        let lowered = body.lowercased()
        return officialMarkers.contains { lowered.contains($0.lowercased()) }
    }
}
