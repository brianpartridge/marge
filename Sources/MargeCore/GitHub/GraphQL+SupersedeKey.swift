extension GraphQL.DetailNode.Context {
    /// Identifies one check across its runs. A later run of the same job from the same
    /// app, in the same workflow, for the same event replaces the earlier run, as on
    /// the GitHub web page. Checks that differ in one part stay separate.
    public struct SupersedeKey: Hashable, Sendable {
        public let isStatus: Bool
        public let name: String?
        public let appID: Int?
        public let workflowID: Int?
        public let event: String?
    }

    public var supersedeKey: SupersedeKey {
        if typename == "StatusContext" {
            return SupersedeKey(isStatus: true, name: context, appID: nil, workflowID: nil, event: nil)
        }
        let run = checkSuite?.workflowRun
        return SupersedeKey(
            isStatus: false,
            name: name,
            appID: checkSuite?.app?.databaseId,
            workflowID: run?.workflow?.databaseId,
            event: run?.event
        )
    }

    /// True when this entry is not older than `other`, an entry with the same key.
    /// The workflow run number orders the runs of one workflow. The check run id orders
    /// the attempts in one run, and the runs of a check from another app. Neither needs
    /// a start time, which a job that is cancelled before its start does not have.
    public func isNotOlder(than other: Self) -> Bool {
        if typename == "StatusContext" { return (createdAt ?? "") >= (other.createdAt ?? "") }
        let run = checkSuite?.workflowRun?.runNumber ?? 0
        let otherRun = other.checkSuite?.workflowRun?.runNumber ?? 0
        if run != otherRun { return run > otherRun }
        return (databaseId ?? 0) >= (other.databaseId ?? 0)
    }
}
