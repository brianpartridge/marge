import AppKit
import Foundation
import MargeCore
import Testing

@testable import Marge

/// The app model's rules: polling cadence, presentation bookkeeping, docking, and settings.
@MainActor
@Suite("AppModel", .serialized)
struct AppModelTests {
    private let defaults = UserDefaults.standard

    /// A model on sample data with throwaway stores, without any polling.
    private func makeModel() -> AppModel {
        let temp = FileManager.default.temporaryDirectory
        let tag = UUID().uuidString
        return AppModel(
            source: SamplePullRequestSource(),
            store: ReviewedHeadsStore(fileURL: temp.appending(path: "marge-tests-reviewed-\(tag).json")),
            rowStateStore: RowStateStore(fileURL: temp.appending(path: "marge-tests-rows-\(tag).json")),
            sessionIndex: .empty,
            autoStart: false
        )
    }

    private func clearIntervals() {
        defaults.removeObject(forKey: SettingsKey.pollIntervalSeconds)
        defaults.removeObject(forKey: SettingsKey.activePollIntervalSeconds)
    }

    @Test func pollIntervalFollowsPresentationAndIdle() {
        clearIntervals()
        defer { clearIntervals() }
        let model = makeModel()
        let window = NSObject()
        let id = ObjectIdentifier(window)
        #expect(model.pollInterval == .seconds(SettingsKey.defaultPollIntervalSeconds))

        model.setListPresented(id, true)
        defer { model.pollTask?.cancel() }
        #expect(model.isListPresented)
        #expect(model.pollInterval == .seconds(SettingsKey.defaultActivePollIntervalSeconds))

        model.isUserIdle = true
        #expect(model.pollInterval == .seconds(SettingsKey.defaultPollIntervalSeconds))
        model.isUserIdle = false

        defaults.set(7, forKey: SettingsKey.activePollIntervalSeconds)
        #expect(model.pollInterval == .seconds(5), "a stored interval snaps to the nearest choice")

        model.setListPresented(id, false)
        #expect(!model.isListPresented)
        #expect(model.pollInterval == .seconds(SettingsKey.defaultPollIntervalSeconds))
    }

    @Test func presentedWindowsAreCountedUntilTheLastOneHides() {
        let model = makeModel()
        defer { model.pollTask?.cancel() }
        let first = NSObject()
        let second = NSObject()
        model.setListPresented(ObjectIdentifier(first), true)
        model.setListPresented(ObjectIdentifier(second), true)
        model.setListPresented(ObjectIdentifier(first), false)
        #expect(model.isListPresented, "the second window is still on screen")
        model.setListPresented(ObjectIdentifier(second), false)
        #expect(!model.isListPresented)
        model.setListPresented(ObjectIdentifier(second), false)
        #expect(!model.isListPresented, "hiding twice is harmless")
    }

    @Test func pollIntervalChoicesSnapToTheNearest() {
        #expect(SettingsKey.nearestPollIntervalChoice(to: 0) == 5)
        #expect(SettingsKey.nearestPollIntervalChoice(to: 7) == 5)
        #expect(SettingsKey.nearestPollIntervalChoice(to: 13) == 15)
        #expect(SettingsKey.nearestPollIntervalChoice(to: 300) == 300)
        #expect(SettingsKey.nearestPollIntervalChoice(to: 100_000) == 900)
    }

    @Test func dockTargetUsesTheRememberedFrameOnlyWhenOnScreen() throws {
        let screen = try #require(NSScreen.main)
        let visible = screen.visibleFrame
        let model = makeModel()
        defer { defaults.removeObject(forKey: SettingsKey.popDownFrame) }

        let home = NSRect(x: visible.minX + 50, y: visible.maxY - 300, width: 500, height: 300)
        model.notePopDownFrame(home)
        let target = model.dockTarget()
        #expect(target.minX == home.minX && target.maxY == home.maxY)
        #expect(target.size == NSSize(width: 460, height: 400), "the panel is closed, so the default size applies")

        model.popDownFrame = NSRect(x: 1_000_000, y: 1_000_000, width: 500, height: 300)
        let fallback = model.dockTarget()
        #expect(fallback.maxY == visible.maxY - 2, "a frame off every screen falls back to the menu bar")
        #expect(fallback.minX >= visible.minX && fallback.maxX <= visible.maxX)
    }

    @Test func toggleFleetListPersistsTheChoice() {
        defaults.set(false, forKey: SettingsKey.fleetInList)
        defaults.removeObject(forKey: SettingsKey.fleetEnabled)
        defer { defaults.removeObject(forKey: SettingsKey.fleetInList) }
        let model = makeModel()
        #expect(!model.showsFleetInList)
        model.toggleFleetList()
        #expect(model.showsFleetInList)
        #expect(defaults.bool(forKey: SettingsKey.fleetInList))
        model.toggleFleetList()
        #expect(!model.showsFleetInList)
    }

    @Test func listGroupingPersistsTheChoice() async {
        defaults.removeObject(forKey: SettingsKey.listGrouping)
        defer { defaults.removeObject(forKey: SettingsKey.listGrouping) }
        let model = makeModel()
        await model.refresh()
        #expect(model.listGrouping == .status)
        #expect(model.listGroups.count > 1)

        model.setListGrouping(.repository)
        #expect(defaults.string(forKey: SettingsKey.listGrouping) == "repository")
        #expect(model.listGroups.map(\.title) == ["example/widgets"])
        #expect(model.sortedPullRequests.count == PullRequest.samples.count)
        #expect(makeModel().listGrouping == .repository, "a new model reads the stored choice")
    }

    @Test func collapsedGroupsPersistAndToggle() {
        defaults.removeObject(forKey: SettingsKey.collapsedGroups)
        defer { defaults.removeObject(forKey: SettingsKey.collapsedGroups) }
        let model = makeModel()
        let id = ListGroup.id(for: .wip)
        #expect(!model.isCollapsed(id))

        model.toggleCollapsed(id)
        model.toggleCollapsed(ListGroup.fleetID)
        #expect(model.isCollapsed(id))
        #expect(defaults.stringArray(forKey: SettingsKey.collapsedGroups) == [ListGroup.fleetID, id])
        #expect(makeModel().isCollapsed(id), "a new model reads the stored state")

        model.toggleCollapsed(id)
        #expect(!model.isCollapsed(id))
        #expect(model.isCollapsed(ListGroup.fleetID), "other groups keep their state")
    }

    @Test func openAllTooltipNamesTheCount() {
        #expect(OpenAllButton.help(count: 1) == "Open 1 pull request in the browser")
        #expect(OpenAllButton.help(count: 4) == "Open all 4 pull requests in the browser")
    }

    @Test func menuBarCountsPersistTheHiddenSections() {
        defaults.removeObject(forKey: SettingsKey.menuBarHiddenSections)
        defer { defaults.removeObject(forKey: SettingsKey.menuBarHiddenSections) }
        let model = makeModel()
        #expect(ListSection.allCases.allSatisfy(model.showsMenuBarCount(for:)), "each count shows by default")

        model.setMenuBarCount(.wip, shown: false)
        model.setMenuBarCount(.merging, shown: false)
        #expect(!model.showsMenuBarCount(for: .wip))
        #expect(model.showsMenuBarCount(for: .readyForYou))
        #expect(defaults.stringArray(forKey: SettingsKey.menuBarHiddenSections) == ["0", "3"])
        #expect(makeModel().menuBarHiddenSections == [.merging, .wip], "a new model reads the stored choice")

        model.setMenuBarCount(.wip, shown: true)
        #expect(model.menuBarHiddenSections == [.merging])
        #expect(defaults.stringArray(forKey: SettingsKey.menuBarHiddenSections) == ["0"])
    }

    @Test func menuBarCountsIgnoreStoredValuesThatNameNoSection() {
        defaults.set(["1", "9", "eye"], forKey: SettingsKey.menuBarHiddenSections)
        defer { defaults.removeObject(forKey: SettingsKey.menuBarHiddenSections) }
        #expect(makeModel().menuBarHiddenSections == [.readyForYou])
    }

    @Test func refreshStoresTheSnapshot() async {
        let model = makeModel()
        await model.refresh()
        #expect(model.pullRequests.count == PullRequest.samples.count)
        #expect(model.lastRefresh != nil)
        #expect(model.rateLimit?.remaining == 5000)
        #expect(!model.mergeQueues.isEmpty)
        #expect(model.lastError == nil)
    }

    @Test func sampleBudgetComesFromTheEnvironment() {
        setenv("MARGE_BUDGET", "400", 1)
        defer { unsetenv("MARGE_BUDGET") }
        #expect(AppModel.sampleSource.remainingBudget == 400)
        unsetenv("MARGE_BUDGET")
        #expect(AppModel.sampleSource.remainingBudget == 5000)
    }

    @Test func runnersTokenOverrideSkipsTheKeychain() async {
        setenv("MARGE_RUNNERS_TOKEN", "override", 1)
        defer { unsetenv("MARGE_RUNNERS_TOKEN") }
        #expect(await RunnersTokenStore.load() == "override")
        setenv("MARGE_RUNNERS_TOKEN", "", 1)
        #expect(await RunnersTokenStore.load() == nil, "an empty override means no token, without a keychain read")
    }
}
