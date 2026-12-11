import Foundation

extension GraphQL {
    /// Builds one query with an alias per pull request. `isRequired` needs the number
    /// inline, so the query cannot use a shared variable for it.
    public static func detailQuery(for ids: [PullRequestID]) -> String {
        let selections = ids.enumerated().map { index, id in
            """
              pr\(index): repository(owner: \(quote(id.owner)), name: \(quote(id.repository))) {
                pullRequest(number: \(id.number)) {
                  ...Detail
                  commits(last: 1) { nodes { commit { statusCheckRollup { state contexts(first: 100) { nodes {
                    __typename
                    ... on CheckRun {
                      name status conclusion databaseId isRequired(pullRequestNumber: \(id.number))
                      checkSuite { app { databaseId } workflowRun { event runNumber workflow { databaseId } } }
                    }
                    ... on StatusContext { context state createdAt isRequired(pullRequestNumber: \(id.number)) }
                  } } } } } }
                }
              }
            """
        }
        return """
            query MargeDetail {
            \(selections.joined(separator: "\n"))
              rateLimit { cost remaining limit resetAt }
            }
            fragment Detail on PullRequest {
              id number headRefOid body
              reviewRequests(first: 20) { nodes { requestedReviewer {
                __typename
                ... on User { login }
                ... on Bot { login }
                ... on Team { slug }
              } } }
              latestReviews(first: 30) { nodes { author { __typename login } state submittedAt commit { oid } } }
              reviews(last: 30) { nodes { id author { __typename login } state submittedAt commit { oid } body } }
              reviewThreads(first: 100) {
                totalCount
                nodes {
                  isResolved isOutdated
                  comments(first: 1) { nodes { author { login } pullRequestReview { id } } }
                }
              }
              authors: commits(first: 100) { nodes { commit { author { email } } } }
            }
            """
    }
}
