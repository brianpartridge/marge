import AppKit
import Foundation
import MargeCore
import Testing

@testable import Marge

/// The menu bar item: which counts it shows, and the image that `MenuBarExtra` gets.
@MainActor
@Suite("Menu bar item")
struct MenuBarItemTests {
    /// Two pull requests that merge, four ready for the owner, and one in work.
    private let rollup = Rollup(rows: [
        (.merging, .merging), (.merging, .merging),
        (.needsSelfReview, .readyForYou), (.needsSelfReview, .readyForYou),
        (.readyToMerge, .readyForYou), (.readyToMerge, .readyForYou),
        (.working, .wip),
    ])
    private let degraded = FleetHealth(laneCount: 3, downLanes: [.init(name: "lane-2", since: .distantPast)])

    @Test func spokenTextNamesEachShownCount() {
        let label = MenuBarLabel(rollup: rollup)
        #expect(label.spokenText == "Marge, 2 merging, 4 ready for you, 1 wip")
    }

    @Test func spokenTextLeavesOutHiddenSections() {
        let label = MenuBarLabel(rollup: rollup, hiddenSections: [.merging, .wip])
        #expect(label.spokenText == "Marge, 4 ready for you")
        #expect(MenuBarLabel(rollup: rollup, hiddenSections: Set(ListSection.allCases)).spokenText == "Marge")
    }

    @Test func spokenTextEndsWithTheDegradedFleet() {
        let label = MenuBarLabel(rollup: rollup, hiddenSections: [.merging, .wip], fleetHealth: degraded)
        #expect(label.spokenText == "Marge, 4 ready for you, CI fleet 2/3")
    }

    /// `MenuBarExtra` keeps one image. The whole row must be in it, so each count adds width.
    @Test func imageGrowsWithEachShownCount() throws {
        let none = try #require(
            MenuBarItem.image(of: MenuBarLabel(rollup: rollup, hiddenSections: Set(ListSection.allCases))))
        let one = try #require(MenuBarItem.image(of: MenuBarLabel(rollup: rollup, hiddenSections: [.merging, .wip])))
        let all = try #require(MenuBarItem.image(of: MenuBarLabel(rollup: rollup)))
        #expect(none.size.width < one.size.width)
        #expect(one.size.width < all.size.width)
        #expect(none.size.height == all.size.height)
    }

    @Test func imageIsATemplateWhileTheFleetIsHealthy() throws {
        let image = try #require(MenuBarItem.image(of: MenuBarLabel(rollup: rollup)))
        #expect(image.isTemplate, "a template follows the menu bar's color")
    }

    /// A template has one color. The red fleet count needs an image that keeps its colors.
    @Test func imageKeepsItsColorsWhileTheFleetIsDegraded() throws {
        let healthy = try #require(MenuBarItem.image(of: MenuBarLabel(rollup: rollup)))
        let image = try #require(MenuBarItem.image(of: MenuBarLabel(rollup: rollup, fleetHealth: degraded)))
        #expect(!image.isTemplate)
        #expect(image.size.width > healthy.size.width, "the fleet count comes after the section counts")
    }
}
