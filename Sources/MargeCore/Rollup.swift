import Foundation

/// Counts of pull requests by phase, plus the single phase the menu bar icon should show.
public struct Rollup: Hashable, Sendable {
    public let counts: [Phase: Int]

    public init(phases: [Phase]) {
        var counts: [Phase: Int] = [:]
        for phase in phases {
            counts[phase, default: 0] += 1
        }
        self.counts = counts
    }

    public var total: Int { counts.values.reduce(0, +) }

    public func count(_ phase: Phase) -> Int { counts[phase] ?? 0 }

    /// Count of pull requests in a section.
    public func count(_ section: ListSection) -> Int {
        counts.reduce(0) { total, entry in
            ListSection(phase: entry.key) == section ? total + entry.value : total
        }
    }

    /// The most urgent phase present, or nil when there are no open pull requests.
    public var headline: Phase? { counts.keys.max() }

    /// Pull requests that need the owner to act: self-review or unblock.
    public var needsOwner: Int { count(.needsSelfReview) + count(.blocked) }

    /// Text for the menu bar badge. Nil hides the badge.
    public var badge: String? {
        needsOwner > 0 ? String(needsOwner) : nil
    }
}
