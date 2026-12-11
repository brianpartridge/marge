extension PullRequestAssembler {
    /// Keeps the latest run of each check. GitHub lists every run on the head commit, also
    /// the runs that a later run replaced: a cancelled run, or a failed run before a re-run.
    /// The web page shows only the latest run, so an old failure must not count.
    /// Entries of equal age keep the later entry.
    static func latestRuns(_ contexts: [GraphQL.DetailNode.Context]) -> [GraphQL.DetailNode.Context] {
        var order: [GraphQL.DetailNode.Context.SupersedeKey] = []
        var latest: [GraphQL.DetailNode.Context.SupersedeKey: GraphQL.DetailNode.Context] = [:]
        for context in contexts {
            let key = context.supersedeKey
            guard let current = latest[key] else {
                order.append(key)
                latest[key] = context
                continue
            }
            if context.isNotOlder(than: current) { latest[key] = context }
        }
        return order.compactMap { latest[$0] }
    }
}
