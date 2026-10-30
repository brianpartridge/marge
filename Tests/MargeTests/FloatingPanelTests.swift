import AppKit
import SwiftUI
import Testing

@testable import Marge

/// The floating panel never activates Marge, so its clicks need no second press,
/// and AppKit never takes a press on a row as a window drag.
@MainActor
@Suite("Floating panel")
struct FloatingPanelTests {
    @Test func hostingViewAcceptsTheFirstClickAndNeverDragsTheWindow() {
        let hosting = PanelHostingView(rootView: Text("Marge"))
        #expect(hosting.acceptsFirstMouse(for: nil))
        #expect(!hosting.mouseDownCanMoveWindow)
    }

    @Test func panelLeavesWindowDragsToTheMenuView() {
        let controller = FloatingPanelController()
        controller.show(Text("Marge"), at: NSRect(x: 100, y: 100, width: 300, height: 200))
        defer { controller.close() }
        let panel = controller.window
        #expect(panel != nil)
        #expect(panel?.isMovableByWindowBackground == false)
        #expect(panel?.styleMask.contains(.nonactivatingPanel) == true)
        #expect(panel?.contentView?.subviews.first is PanelHostingView<Text>)
    }
}
