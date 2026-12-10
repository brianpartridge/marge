extension PullRequestAssembler {
    /// Keeps the latest run of each check. GitHub lists every run on the head commit, also
    /// the runs that a later run replaced: a cancelled run, or a failed run before a re-run.
    /// The web page shows only the latest run, so an old failure must not count.
    /// A run without a time is not started, so it is the newest. Equal times keep the later entry.
    static func latestRuns(_ contexts: [GraphQL.DetailNode.Context]) -> [GraphQL.DetailNode.Context] {
        var order: [String] = []
        var latest: [String: GraphQL.DetailNode.Context] = [:]
        for context in contexts {
            let key = context.supersedeKey
            guard let current = latest[key] else {
                order.append(key)
                latest[key] = context
                continue
            }
            if let time = context.orderTime, let currentTime = current.orderTime, time < currentTime { continue }
            if context.orderTime != nil, current.orderTime == nil { continue }
            latest[key] = context
        }
        return order.compactMap { latest[$0] }
    }
}
