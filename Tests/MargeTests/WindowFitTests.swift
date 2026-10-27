import AppKit
import Testing

@testable import Marge

/// The window fit keeps the top edge where it is and moves the bottom edge.
@MainActor
@Suite("Window fit")
struct WindowFitTests {
    private func makeWindow() throws -> NSWindow {
        let visible = try #require(NSScreen.main).visibleFrame
        let rect = NSRect(x: visible.minX + 100, y: visible.minY + 500, width: 300, height: 200)
        return NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
    }

    @Test func growingKeepsTheTopEdge() throws {
        let window = try makeWindow()
        let before = window.frame
        #expect(FloatingPanelController.fit(window: window, to: CGSize(width: 300, height: 350)))
        #expect(window.frame.maxY == before.maxY)
        #expect(window.frame.height == 350)
        #expect(window.frame.minX == before.minX)
    }

    @Test func shrinkingKeepsTheTopEdge() throws {
        let window = try makeWindow()
        let before = window.frame
        #expect(FloatingPanelController.fit(window: window, to: CGSize(width: 300, height: 120)))
        #expect(window.frame.maxY == before.maxY)
        #expect(window.frame.height == 120)
    }

    @Test func sameSizeOrEmptySizeIsNoFit() throws {
        let window = try makeWindow()
        #expect(!FloatingPanelController.fit(window: window, to: CGSize(width: 300, height: 200)))
        #expect(!FloatingPanelController.fit(window: window, to: .zero))
    }

    @Test func fitStaysAboveTheScreenBottom() throws {
        let visible = try #require(NSScreen.main).visibleFrame
        let rect = NSRect(x: visible.minX + 100, y: visible.minY + 10, width: 300, height: 100)
        let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        #expect(FloatingPanelController.fit(window: window, to: CGSize(width: 300, height: 400)))
        #expect(window.frame.minY == visible.minY, "the bottom edge is clamped to the screen")
    }
}
