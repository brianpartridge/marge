import AppKit

/// Debug aid: `MARGE_MENUBAR_SNAPSHOT=<path.png>` writes the live menu bar item to a PNG.
///
/// `--snapshot` renders the label as a SwiftUI view. The menu bar draws what `MenuBarExtra`
/// makes of that label, which can differ. This probe captures the status bar button
/// itself, three seconds after launch, on a light and on a dark background:
/// `<path>.png` and `<path>-dark.png`. It also logs the button's image and title.
@MainActor
enum StatusItemSnapshot {
    static func schedule() {
        guard let path = ProcessInfo.processInfo.environment["MARGE_MENUBAR_SNAPSHOT"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard let button = AppDelegate.statusBarButton() else {
                print("Menu bar snapshot: no status bar button")
                return
            }
            let imageSize = button.image?.size ?? .zero
            let template = button.image?.isTemplate ?? false
            print("Menu bar item: image=\(imageSize) template=\(template) title='\(button.title)'")
            let dark = (path as NSString).deletingPathExtension + "-dark.png"
            write(button, appearance: .aqua, background: NSColor(white: 0.93, alpha: 1), to: path)
            write(button, appearance: .darkAqua, background: NSColor(white: 0.15, alpha: 1), to: dark)
            fflush(stdout)
        }
    }

    /// Draws the button in the named appearance over a background that looks like a menu bar.
    private static func write(
        _ button: NSStatusBarButton, appearance: NSAppearance.Name, background: NSColor, to path: String
    ) {
        let previous = button.appearance
        button.appearance = NSAppearance(named: appearance)
        defer { button.appearance = previous }
        // `cacheDisplay` paints a white background under the button, which hides light
        // glyphs. The button's layer draws the button alone. Its render replaces what the
        // bitmap holds, so the background goes in afterwards, under a copy of the render.
        button.display()
        let size = button.bounds.size
        let bounds = CGRect(origin: .zero, size: size)
        let scale = button.window?.backingScaleFactor ?? 2
        guard let layer = button.layer,
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext
        else { return }
        context.scaleBy(x: scale, y: scale)
        context.saveGState()
        // The layer's rows run from the top.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        layer.render(in: context)
        context.restoreGState()
        guard let glyphs = context.makeImage() else { return }
        context.setFillColor(background.cgColor)
        context.fill(bounds)
        context.draw(glyphs, in: bounds)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            print("Wrote \(path) at \(Int(button.bounds.width))x\(Int(button.bounds.height)) points")
        } catch {
            print("Menu bar snapshot: \(error.localizedDescription)")
        }
    }
}
