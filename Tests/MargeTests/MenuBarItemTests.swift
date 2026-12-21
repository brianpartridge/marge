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

    /// The image picks its drawing from the appearance that is current when it draws.
    @Test func degradedImageFollowsTheAppearanceAndKeepsTheFleetRed() throws {
        let image = try #require(MenuBarItem.image(of: MenuBarLabel(rollup: rollup, fleetHealth: degraded)))
        let light = try opaquePixels(of: image, in: .aqua)
        let dark = try opaquePixels(of: image, in: .darkAqua)

        let lightHasBlack = light.contains { $0.isBlack }
        let lightHasWhite = light.contains { $0.isWhite }
        let darkHasWhite = dark.contains { $0.isWhite }
        let darkHasBlack = dark.contains { $0.isBlack }
        let lightHasRed = light.contains { $0.isRed }
        let darkHasRed = dark.contains { $0.isRed }
        #expect(lightHasBlack, "the glyphs and counts are dark on a light menu bar")
        #expect(!lightHasWhite)
        #expect(darkHasWhite, "the glyphs and counts are light on a dark menu bar")
        #expect(!darkHasBlack)
        #expect(lightHasRed, "the fleet count is red on a light menu bar")
        #expect(darkHasRed, "the fleet count is red on a dark menu bar")
    }

    private struct Pixel {
        let red: UInt8
        let green: UInt8
        let blue: UInt8

        var isBlack: Bool { red < 40 && green < 40 && blue < 40 }
        var isWhite: Bool { red > 215 && green > 215 && blue > 215 }
        var isRed: Bool { red > 180 && green < 110 && blue < 110 }
    }

    /// Draws the image at two pixels for each point with the named appearance current, and
    /// returns the pixels that are fully opaque. The edges of a glyph blend, so they are left out.
    private func opaquePixels(of image: NSImage, in appearance: NSAppearance.Name) throws -> [Pixel] {
        let width = Int(image.size.width.rounded(.up)) * 2
        let height = Int(image.size.height.rounded(.up)) * 2
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = NSSize(width: width / 2, height: height / 2)
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        let named = try #require(NSAppearance(named: appearance))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        named.performAsCurrentDrawingAppearance {
            image.draw(in: NSRect(origin: .zero, size: bitmap.size))
        }
        NSGraphicsContext.restoreGraphicsState()

        let data = try #require(bitmap.bitmapData)
        var pixels: [Pixel] = []
        for row in 0..<height {
            for column in 0..<width {
                let offset = row * bitmap.bytesPerRow + column * 4
                guard data[offset + 3] == 255 else { continue }
                pixels.append(Pixel(red: data[offset], green: data[offset + 1], blue: data[offset + 2]))
            }
        }
        return pixels
    }
}
