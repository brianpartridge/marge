import Foundation
import Testing

@testable import MargeCore

@Suite("IssueReferences")
struct IssueReferencesTests {
    @Test func usesTheExactLinkFromTheBody() {
        let refs = IssueReferences.find(
            inTitle: "Fix the loader (ENG-1707)",
            body: "Closes [ENG-1707](https://linear.app/example/issue/ENG-1707).",
            repository: "example/widget-app"
        )
        #expect(refs.map(\.key) == ["ENG-1707"])
        #expect(refs[0].url.absoluteString == "https://linear.app/example/issue/ENG-1707")
    }

    @Test func borrowsTheWorkspaceFromAnotherBodyLink() {
        let refs = IssueReferences.find(
            inTitle: "ENG-1 and ENG-2",
            body: "Part of https://linear.app/example/issue/ENG-900",
            repository: "o/r"
        )
        #expect(
            refs.map(\.url.absoluteString) == [
                "https://linear.app/example/issue/ENG-1", "https://linear.app/example/issue/ENG-2",
            ])
    }

    @Test func usesTheConfiguredWorkspace() {
        let refs = IssueReferences.find(inTitle: "ABC-12: thing", body: nil, repository: "o/r", linearWorkspace: "acme")
        #expect(refs.map(\.url.absoluteString) == ["https://linear.app/acme/issue/ABC-12"])
    }

    @Test func dropsKeysWithNoWayToLink() {
        #expect(IssueReferences.find(inTitle: "ABC-12: thing", body: "no links", repository: "o/r").isEmpty)
    }

    @Test func linksIssueNumbersToTheRepository() {
        let refs = IssueReferences.find(inTitle: "Fix crash #42, see #42 and #7", body: nil, repository: "o/r")
        #expect(refs.map(\.key) == ["#42", "#7"])
        #expect(refs[0].url.absoluteString == "https://github.com/o/r/issues/42")
    }

    @Test func ignoresLookalikes() {
        let refs = IssueReferences.find(inTitle: "Use UTF-8 and ISO-8601 dates, v1.2#3", body: nil, repository: "o/r")
        #expect(refs.isEmpty)
    }
}
