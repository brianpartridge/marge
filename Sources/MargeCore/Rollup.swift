import Foundation

/// Counts of pull requests by phase and by section, plus the phase the menu bar icon should show.
public struct Rollup: Hashable, Sendable {
    public let counts: [Phase: Int]
    public let sectionCounts: [ListSection: Int]

    /// - Parameter rows: The phase and the listed section of every pull request.
    public init(rows: [(phase: Phase, section: ListSection)]) {
        var counts: [Phase: Int] = [:]
        var sectionCounts: [ListSection: Int] = [:]
        for row in rows {
            counts[row.phase, default: 0] += 1
            sectionCounts[row.section, default: 0] += 1
        }
        self.counts = counts
        self.sectionCounts = sectionCounts
    }

    /// Counts phases alone. Each section is the one its phase implies.
    public init(phases: [Phase]) {
        self.init(rows: phases.map { ($0, ListSection(phase: $0)) })
    }

    public var total: Int { counts.values.reduce(0, +) }

    public func count(_ phase: Phase) -> Int { counts[phase] ?? 0 }

    /// Count of pull requests listed in a section.
    public func count(_ section: ListSection) -> Int { sectionCounts[section] ?? 0 }

    /// The most urgent phase present, or nil when there are no open pull requests.
    public var headline: Phase? { counts.keys.max() }

    /// Pull requests that need the owner to act: self-review or unblock.
    public var needsOwner: Int { count(.needsSelfReview) + count(.blocked) }

    /// Text for the menu bar badge. Nil hides the badge.
    public var badge: String? {
        needsOwner > 0 ? String(needsOwner) : nil
    }
}
