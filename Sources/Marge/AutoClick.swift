import AppKit
import Foundation

/// Debug aids that drive the open list window with posted mouse events.
///
/// `MARGE_AUTO_CLICK_AT=<seconds>:<x>,<y>[;…]` clicks at each delay.
/// `MARGE_AUTO_DRAG_AT=<seconds>:<x>,<y>-><x>,<y>[;…]` presses at the first point,
/// drags to the second, and releases. `x` and `y` are points from the window's
/// top-left corner, so they match a `--snapshot` render. Use them with
/// `MARGE_DRY_OPEN=1`, so a hit prints its URL instead of opening a browser.
/// `MARGE_CLICK_SNAPSHOT=<prefix>` writes `<prefix>-<n>.png` of the window before
/// each click, to check what sits under the pointer.
///
/// Posted events reach SwiftUI's gestures like a user's click, but they skip what
/// only the real pointer brings: hover states, tooltips, AppKit's first-click and
/// window-drag checks on the view under the pointer.
@MainActor
enum AutoClick {
    private static var clicks = 0

    static func schedule() {
        let environment = ProcessInfo.processInfo.environment
        for item in (environment["MARGE_AUTO_CLICK_AT"] ?? "").split(separator: ";") {
            guard let (seconds, points) = parse(item), points.count == 1 else { continue }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                click(at: points[0])
            }
        }
        for item in (environment["MARGE_AUTO_DRAG_AT"] ?? "").split(separator: ";") {
            guard let (seconds, points) = parse(item), points.count == 2 else { continue }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                drag(from: points[0], to: points[1])
            }
        }
    }

    /// `<seconds>:<x>,<y>[-><x>,<y>]`.
    private static func parse(_ item: Substring) -> (Double, [NSPoint])? {
        let parts = item.split(separator: ":")
        guard parts.count == 2, let seconds = Double(parts[0]) else { return nil }
        let points = parts[1].components(separatedBy: "->").compactMap { text -> NSPoint? in
            let coordinates = text.split(separator: ",").compactMap { Double($0) }
            guard coordinates.count == 2 else { return nil }
            return NSPoint(x: coordinates[0], y: coordinates[1])
        }
        return points.isEmpty ? nil : (seconds, points)
    }

    /// The visible pop-down or floating panel.
    static func listWindow() -> NSWindow? {
        NSApp.windows.first { window in
            guard window.isVisible, !AppDelegate.isStatusBarWindow(window) else { return false }
            let name = String(describing: type(of: window))
            return name.contains("MenuBarExtraWindow") || window is NSPanel
        }
    }

    /// Posts a mouse down and up at `point`, measured from the window's top-left corner.
    static func click(at point: NSPoint) {
        guard let window = listWindow(), let content = window.contentView else {
            MenuDebug.log("auto-click-at: no list window is visible")
            return
        }
        let location = windowLocation(of: point, in: content)
        let hitView = content.hitTest(content.convert(location, from: nil))
        let hit = hitView.map { String(describing: type(of: $0)) } ?? "nothing"
        let moves = hitView?.mouseDownCanMoveWindow ?? false
        let first = hitView?.acceptsFirstMouse(for: nil) ?? false
        MenuDebug.log(
            "auto-click-at: \(point) in \(type(of: window)) \(window.frame) hits \(hit)"
                + " firstMouse=\(first) movesWindow=\(moves) key=\(window.isKeyWindow)")
        if let prefix = ProcessInfo.processInfo.environment["MARGE_CLICK_SNAPSHOT"] {
            clicks += 1
            _ = RenderPreview.writePNG(of: content, to: "\(prefix)-\(clicks).png")
        }
        post(.mouseMoved, at: location, in: window)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            post(.leftMouseDown, at: location, in: window)
            post(.leftMouseUp, at: location, in: window)
        }
    }

    /// Presses at `start`, drags to `end` in steps, and releases.
    static func drag(from start: NSPoint, to end: NSPoint) {
        guard let window = listWindow(), let content = window.contentView else {
            MenuDebug.log("auto-drag-at: no list window is visible")
            return
        }
        MenuDebug.log("auto-drag-at: \(start) to \(end) in \(type(of: window)) \(window.frame)")
        let steps = 8
        post(.leftMouseDown, at: windowLocation(of: start, in: content), in: window)
        for step in 1...steps {
            let fraction = Double(step) / Double(steps)
            let point = NSPoint(
                x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(step)) {
                post(.leftMouseDragged, at: windowLocation(of: point, in: content), in: window)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(steps + 1)) {
            post(.leftMouseUp, at: windowLocation(of: end, in: content), in: window)
        }
    }

    /// A point from the content's top-left corner, in window coordinates.
    private static func windowLocation(of point: NSPoint, in content: NSView) -> NSPoint {
        let fromBottom = content.isFlipped ? point.y : content.bounds.height - point.y
        return content.convert(NSPoint(x: point.x, y: fromBottom), to: nil)
    }

    private static func post(_ type: NSEvent.EventType, at location: NSPoint, in window: NSWindow) {
        let event = NSEvent.mouseEvent(
            with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        if let event {
            NSApp.postEvent(event, atStart: false)
        }
    }
}
