import Foundation

/// Lines added and deleted by a pull request, as GitHub reports them.
public struct DiffStat: Hashable, Sendable, Codable {
    public let additions: Int
    public let deletions: Int

    public init(additions: Int, deletions: Int) {
        self.additions = max(additions, 0)
        self.deletions = max(deletions, 0)
    }

    public var total: Int { additions + deletions }

    /// How a bar of `count` boxes splits into added, deleted, and empty boxes.
    public struct Blocks: Hashable, Sendable {
        public let added: Int
        public let deleted: Int
        public let empty: Int
    }

    /// Splits a bar of `count` boxes the way GitHub draws its diff stat.
    ///
    /// A change smaller than `count` lines fills one box per line. A larger change fills
    /// every box. The filled boxes split by the ratio of additions to deletions, and a side
    /// with at least one line keeps at least one box when two or more boxes are filled.
    public func blocks(count: Int = 5) -> Blocks {
        let filled = min(total, max(count, 0))
        guard filled > 0 else { return Blocks(added: 0, deleted: 0, empty: max(count, 0)) }
        var added = Int((Double(additions) / Double(total) * Double(filled)).rounded())
        if filled >= 2 {
            if additions > 0 { added = max(added, 1) }
            if deletions > 0 { added = min(added, filled - 1) }
        }
        return Blocks(added: added, deleted: filled - added, empty: count - filled)
    }

    /// A short form of a line count: `999`, `1.2k`, `12k`, `1.5M`.
    public static func compact(_ value: Int) -> String {
        func scaled(_ divisor: Double, _ suffix: String) -> String {
            let number = Double(value) / divisor
            if number < 9.95 {
                let text = String(format: "%.1f", number)
                return (text.hasSuffix(".0") ? String(text.dropLast(2)) : text) + suffix
            }
            return "\(Int(number.rounded()))\(suffix)"
        }
        switch value {
        case ..<1000: return "\(value)"
        case ..<999_500: return scaled(1000, "k")
        default: return scaled(1_000_000, "M")
        }
    }
}
