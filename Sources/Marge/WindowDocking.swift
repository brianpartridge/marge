import AppKit

/// Rules for detaching the pop-down by dragging and docking the panel back.
enum WindowDocking {
    /// How far the pop-down must move before releasing it detaches.
    static let detachDistance: CGFloat = 40
    /// How close the panel's top edge must be to the menu bar to dock on release.
    static let dockDistance: CGFloat = 16

    /// True when the window's top edge sits against the menu bar of its screen.
    static func isAgainstMenuBar(_ frame: NSRect, on screen: NSScreen?) -> Bool {
        guard let screen = screen ?? NSScreen.main else { return false }
        return frame.maxY >= screen.visibleFrame.maxY - dockDistance
    }

    static func distance(from origin: NSPoint, to other: NSPoint) -> CGFloat {
        hypot(other.x - origin.x, other.y - origin.y)
    }
}
