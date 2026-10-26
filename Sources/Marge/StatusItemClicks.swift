import AppKit

/// Routes clicks on the menu bar item while the floating panel is out.
///
/// `MenuBarExtra` opens its pop-down on every click, so with the panel out there
/// were two list windows. This monitor swallows such a click and docks the panel
/// instead: it slides under the status item and the pop-down replaces it.
@MainActor
final class StatusItemClickMonitor {
    private var monitor: Any?
    private var swallowedDown = false
    private var isDocking = false
    private let model: () -> AppModel?

    init(model: @escaping () -> AppModel?) {
        self.model = model
    }

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            // Nil from `handle` swallows the event, so it must not fall back to `event`.
            guard let self else { return event }
            return self.handle(event)
        }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .leftMouseDown:
            guard let model = model(), model.isDetached, Self.hitsStatusItem(event) else { return event }
            swallowedDown = true
            MenuDebug.log("status item click while detached: docking (already docking: \(isDocking))")
            if !isDocking {
                isDocking = true
                model.dock { [weak self] in
                    self?.isDocking = false
                    MenuDebug.log("docked: visible windows \(Self.visibleWindowNames())")
                }
            }
            return nil
        case .leftMouseUp:
            guard swallowedDown else { return event }
            swallowedDown = false
            return nil
        default:
            return event
        }
    }

    /// True when the event lands on the status bar button that `MenuBarExtra` created.
    private static func hitsStatusItem(_ event: NSEvent) -> Bool {
        guard let window = event.window, AppDelegate.isStatusBarWindow(window),
            let button = AppDelegate.findStatusBarButton(in: window.contentView)
        else { return false }
        return button.bounds.contains(button.convert(event.locationInWindow, from: nil))
    }

    /// The classes of the visible windows, for the debug log.
    private static func visibleWindowNames() -> [String] {
        NSApp.windows.filter(\.isVisible).map { String(describing: type(of: $0)) }
    }
}
