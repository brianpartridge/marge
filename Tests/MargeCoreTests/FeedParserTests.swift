import Foundation
import Testing

@testable import MargeCore

@Suite("FeedParser")
struct FeedParserTests {
    private let feed = """
        [
          {"id": "1", "unread": true, "reason": "author", "updated_at": "2026-09-25T18:46:53Z",
           "subject": {"title": "A", "url": "https://api.github.com/repos/onesilo/onesilo-apple/pulls/388",
                       "type": "PullRequest"},
           "repository": {"full_name": "onesilo/onesilo-apple"}},
          {"id": "2", "unread": false, "reason": "review_requested", "updated_at": "2026-09-25T18:09:09Z",
           "subject": {"title": "B", "url": "https://api.github.com/repos/onesilo/onesilo-apple/pulls/389",
                       "type": "PullRequest"},
           "repository": {"full_name": "onesilo/onesilo-apple"}},
          {"id": "3", "unread": true, "reason": "subscribed", "updated_at": "2026-09-25T18:50:00Z",
           "subject": {"title": "An issue", "url": "https://api.github.com/repos/onesilo/onesilo-apple/issues/7",
                       "type": "Issue"},
           "repository": {"full_name": "onesilo/onesilo-apple"}},
          {"id": "4", "reason": "author", "updated_at": "2026-09-25T18:55:00Z",
           "subject": {"title": "No url", "type": "PullRequest"},
           "repository": {"full_name": "onesilo/onesilo-apple"}}
        ]
        """

    @Test func keepsPullRequestsNewerThanSince() {
        let events = FeedParser.events(from: Data(feed.utf8), since: Date(timeIntervalSince1970: 1_790_300_000))
        #expect(events.map(\.id.number) == [388, 389])
        #expect(events.map(\.reason) == ["author", "review_requested"])
        #expect(events[0].id.repositoryName == "onesilo/onesilo-apple")
    }

    @Test func dropsOlderEntries() {
        let since = Date(timeIntervalSince1970: 1_790_361_000)  // 2026-09-25T18:30:00Z
        let events = FeedParser.events(from: Data(feed.utf8), since: since)
        #expect(events.map(\.id.number) == [388])
    }

    @Test func badPayloadIsEmpty() {
        #expect(FeedParser.events(from: Data("nope".utf8), since: .distantPast).isEmpty)
    }
}
