import AppKit
import Foundation
import MargeCore
import SwiftUI

/// `Marge --snapshot <path.png>` renders the menu with sample data to a PNG and exits.
///
/// It hosts `MenuView` in a real window sized to the view's fitting size, which is
/// how the menu bar window sizes itself, then draws the AppKit view tree. Use it to
/// check layout without opening the menu.
enum RenderPreview {
    @MainActor
    static func run(to path: String) async -> Int32 {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let tempStore = ReviewedHeadsStore(
            fileURL: FileManager.default.temporaryDirectory.appending(path: "marge-snapshot-reviewed.json")
        )
        // Start empty, like the real app: the menu window is sized before data arrives.
        // `MARGE_EMPTY=1` renders the state with no open pull requests.
        let wrapped: any PullRequestSource =
            ProcessInfo.processInfo.environment["MARGE_EMPTY"] == "1"
            ? EmptyPullRequestSource() : AppModel.sampleSource
        // `MARGE_DELAY` longer than the render wait captures the refreshing state.
        let delay = ProcessInfo.processInfo.environment["MARGE_DELAY"].flatMap(Double.init) ?? 1
        let source = DelayedPullRequestSource(delay: .seconds(delay), wrapped: wrapped)
        let model = AppModel(source: source, store: tempStore, sessionIndex: .sample, autoStart: false)

        // `MARGE_DETACHED=1` renders the floating panel variant. `MARGE_SETTINGS=1` renders Settings.
        let detached = ProcessInfo.processInfo.environment["MARGE_DETACHED"] == "1"
        let settings = ProcessInfo.processInfo.environment["MARGE_SETTINGS"] == "1"
        let root: AnyView =
            settings
            ? AnyView(SettingsView(model: model, height: Self.settingsHeight).background(Color.white))
            : AnyView(MenuView(model: model, isDetached: detached).background(Color.white))
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.appearance = NSAppearance(named: .aqua)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.orderFrontRegardless()
        // The off-screen window may never report itself visible, so start the refresh here.
        model.startPolling()
        model.startFleetPolling()
        settle()
        let before = hosting.fittingSize
        window.setContentSize(before)
        settle()
        print("Fitting size before data: \(before)")

        // The on-appear refresh is in flight. Wait for it, then wait for layout.
        try? await Task.sleep(for: .seconds(1.5))
        settle()
        let after = hosting.fittingSize
        print("Fitting size after data: \(after)")
        window.setContentSize(after)
        settle()

        guard writePNG(of: hosting, to: path) else { return 1 }
        let size = hosting.bounds.size
        print("Wrote \(path) at \(Int(size.width))x\(Int(size.height)) points, \(model.pullRequests.count) rows")
        window.close()

        let labelPath = (path as NSString).deletingPathExtension + "-menubar.png"
        let label = MenuBarLabel(
            rollup: model.rollup, hiddenSections: model.menuBarHiddenSections, fleetHealth: model.fleetHealth)
        renderLabel(label, to: labelPath)
        return 0
    }

    /// `MARGE_SETTINGS_HEIGHT=<points>` renders Settings taller, to show a pane that scrolls.
    private static var settingsHeight: CGFloat {
        ProcessInfo.processInfo.environment["MARGE_SETTINGS_HEIGHT"].flatMap(Double.init).map { CGFloat($0) }
            ?? SettingsView.size.height
    }

    /// Renders the menu bar label at its fitting size, on a menu-bar-like background.
    @MainActor
    private static func renderLabel(_ label: MenuBarLabel, to path: String) {
        let hosting = NSHostingView(rootView: label.padding(6).background(Color(white: 0.93)))
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.appearance = NSAppearance(named: .aqua)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.orderFrontRegardless()
        settle()
        window.setContentSize(hosting.fittingSize)
        settle()
        if writePNG(of: hosting, to: path) {
            print("Wrote \(path) at \(Int(hosting.bounds.width))x\(Int(hosting.bounds.height)) points")
        }
        window.close()
    }

    /// Draws the view tree to a PNG. Reports failures on stderr.
    @MainActor
    static func writePNG(of view: NSView, to path: String) -> Bool {
        let bounds = view.bounds
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: bounds) else {
            FileHandle.standardError.write(Data("Error: could not create a bitmap.\n".utf8))
            return false
        }
        view.cacheDisplay(in: bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write(Data("Error: could not encode PNG.\n".utf8))
            return false
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            return true
        } catch {
            FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8))
            return false
        }
    }

    struct EmptyPullRequestSource: PullRequestSource {
        func fetchSnapshot() async throws -> Snapshot {
            Snapshot(pullRequests: [], rateLimit: RateLimit(cost: 0, remaining: 5000, limit: 5000, resetAt: .now))
        }
    }

    @MainActor
    private static func settle() {
        for _ in 0..<5 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }
}
