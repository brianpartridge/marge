import Foundation
import Testing

@testable import MargeCore

private func state(
    _ number: Int,
    phase: Phase,
    autoMerge: Bool = false,
    stackKey: String? = nil,
    stackComplete: Bool = false
) -> RowState {
    RowState(
        id: PullRequestID(owner: "o", repository: "r", number: number),
        title: "PR \(number)",
        url: URL(string: "https://github.com/o/r/pull/\(number)")!,
        phase: phase,
        autoMergeEnabled: autoMerge,
        stackKey: stackKey,
        stackComplete: stackComplete
    )
}

private func map(_ states: [RowState]) -> [PullRequestID: RowState] {
    Dictionary(uniqueKeysWithValues: states.map { ($0.id, $0) })
}

@Suite("NotificationPlanner")
struct NotificationPlannerTests {
    @Test func firstRefreshPostsNothing() {
        let events = NotificationPlanner.plan(
            before: [:], after: map([state(1, phase: .needsSelfReview)]), outcomes: [:])
        #expect(events.isEmpty)
    }

    @Test func enteringReadyForYouNotifies() {
        let before = map([state(1, phase: .working), state(2, phase: .needsSelfReview)])
        let after = map([state(1, phase: .needsSelfReview), state(2, phase: .readyToMerge), state(3, phase: .merging)])
        let events = NotificationPlanner.plan(before: before, after: after, outcomes: [:])
        #expect(events.map(\.kind) == [.readyForYou, .readyForYou])
        #expect(events.map(\.body) == ["o/r#1 PR 1", "o/r#3 PR 3"])
        #expect(events[0].url.absoluteString == "https://github.com/o/r/pull/1")
    }

    @Test func readyAgainAfterLeavingNotifiesAgain() {
        let before = map([state(1, phase: .working)])
        let after = map([state(1, phase: .needsSelfReview)])
        #expect(NotificationPlanner.plan(before: before, after: after, outcomes: [:]).count == 1)
    }

    @Test func mergedAndClosedOutcomes() {
        let before = map([state(1, phase: .merging), state(2, phase: .working), state(3, phase: .working)])
        let outcomes: [PullRequestID: PullRequestClosure] = [
            PullRequestID(owner: "o", repository: "r", number: 1): PullRequestClosure(outcome: .merged),
            PullRequestID(owner: "o", repository: "r", number: 2): PullRequestClosure(outcome: .closed),
        ]
        let events = NotificationPlanner.plan(before: before, after: [:], outcomes: outcomes)
        #expect(events.map(\.kind) == [.closed, .merged])
        #expect(events.map(\.title) == ["Closed without merging", "Merged"])
    }

    @Test func ownMergesAndClosesAreQuiet() {
        let before = map([state(1, phase: .merging), state(2, phase: .working)])
        let outcomes: [PullRequestID: PullRequestClosure] = [
            PullRequestID(owner: "o", repository: "r", number: 1): PullRequestClosure(outcome: .merged, byViewer: true),
            PullRequestID(owner: "o", repository: "r", number: 2): PullRequestClosure(outcome: .closed, byViewer: true),
        ]
        #expect(NotificationPlanner.plan(before: before, after: [:], outcomes: outcomes).isEmpty)
    }

    @Test func autoMergeStopped() {
        let before = map([state(1, phase: .merging, autoMerge: true), state(2, phase: .merging, autoMerge: true)])
        let after = map([state(1, phase: .readyToMerge, autoMerge: false), state(2, phase: .blocked, autoMerge: true)])
        let events = NotificationPlanner.plan(before: before, after: after, outcomes: [:])
        #expect(events.map(\.kind) == [.autoMergeStopped, .autoMergeStopped])
        #expect(events.map(\.title) == ["Auto-merge stopped", "Auto-merge blocked"])
    }

    @Test func blockedIsOffByDefault() {
        let before = map([state(1, phase: .working)])
        let after = map([state(1, phase: .blocked)])
        #expect(NotificationPlanner.plan(before: before, after: after, outcomes: [:]).isEmpty)
        let enabled = NotificationSettings(blocked: true)
        let events = NotificationPlanner.plan(before: before, after: after, outcomes: [:], settings: enabled)
        #expect(events.map(\.kind) == [.blocked])
    }

    @Test func stackReadyPostsOncePerStack() {
        let key = "o/r#1,o/r#2"
        let before = map([
            state(1, phase: .needsSelfReview, stackKey: key, stackComplete: false),
            state(2, phase: .working, stackKey: key, stackComplete: false),
        ])
        let after = map([
            state(1, phase: .readyToMerge, stackKey: key, stackComplete: true),
            state(2, phase: .needsSelfReview, stackKey: key, stackComplete: true),
        ])
        let settings = NotificationSettings(readyForYou: false)
        let events = NotificationPlanner.plan(before: before, after: after, outcomes: [:], settings: settings)
        #expect(events.map(\.kind) == [.stackReady])
        #expect(events[0].body == "2 pull requests in o/r: #1, #2")
        #expect(events[0].identifier == "stackReady:\(key)")

        // Still complete on the next refresh: no repeat.
        #expect(NotificationPlanner.plan(before: after, after: after, outcomes: [:], settings: settings).isEmpty)
    }

    @Test func settingsFilterEvents() {
        let before = map([state(1, phase: .working)])
        let after = map([state(1, phase: .needsSelfReview)])
        let off = NotificationSettings(readyForYou: false)
        #expect(NotificationPlanner.plan(before: before, after: after, outcomes: [:], settings: off).isEmpty)
    }
}

@Suite("RowStateStore")
struct RowStateStoreTests {
    @Test func roundTrips() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "marge-rows-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = RowStateStore(fileURL: url)
        #expect(store.load().isEmpty)
        let states = map([state(1, phase: .merging, autoMerge: true, stackKey: "k", stackComplete: true)])
        try store.save(states)
        #expect(store.load() == states)
    }
}
