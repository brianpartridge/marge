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
        let source = DelayedPullRequestSource(delay: .seconds(1), wrapped: SamplePullRequestSource())
        let model = AppModel(source: source, store: tempStore, sessionIndex: .sample, autoStart: false)

        let hosting = NSHostingView(rootView: MenuView(model: model).background(Color.white))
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

        let bounds = hosting.bounds
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: bounds) else {
            FileHandle.standardError.write(Data("Error: could not create a bitmap.\n".utf8))
            return 1
        }
        hosting.cacheDisplay(in: bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write(Data("Error: could not encode PNG.\n".utf8))
            return 1
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
        } catch {
            FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8))
            return 1
        }
        let size = bounds.size
        print("Wrote \(path) at \(Int(size.width))x\(Int(size.height)) points, \(model.pullRequests.count) rows")
        window.close()
        return 0
    }

    @MainActor
    private static func settle() {
        for _ in 0..<5 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }
}
