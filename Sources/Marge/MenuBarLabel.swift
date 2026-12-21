import MargeCore
import SwiftUI

/// The menu bar item: the Marge glyph, then a glyph and count for each non-empty section
/// that Settings does not hide, then the CI fleet's runners up of all runners while the
/// fleet is degraded.
///
/// With no count to show and a healthy fleet only the Marge glyph shows.
struct MenuBarLabel: View {
    let rollup: Rollup
    /// The sections whose count Settings turned off.
    var hiddenSections: Set<ListSection> = []
    var fleetHealth: FleetHealth = .healthy

    /// The label in words, for VoiceOver. The image has no text of its own.
    var spokenText: String {
        var parts = rollup.menuBarCounts(hiding: hiddenSections).map { "\($0.count) \($0.section.title.lowercased())" }
        if fleetHealth.isDegraded {
            parts.append("CI fleet \(fleetHealth.badge)")
        }
        return (["Marge"] + parts).joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 5) {
            GlyphImage(glyph: .octicon("git-merge-16"), size: 15)
            ForEach(rollup.menuBarCounts(hiding: hiddenSections), id: \.section) { item in
                HStack(spacing: 2) {
                    GlyphImage(glyph: item.section.glyph, size: 14)
                    Text(String(item.count))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
            }
            if fleetHealth.isDegraded {
                HStack(spacing: 2) {
                    GlyphImage(glyph: .octicon("server-16"), size: 14)
                    Text(fleetHealth.badge)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(.red)
            }
        }
    }
}

/// What `MenuBarExtra` gets as its label: the whole `MenuBarLabel` as one image.
///
/// `MenuBarExtra` keeps only the first image and the first text of its label, and it
/// drops the color of that text. Given the row of glyphs and counts, the menu bar showed
/// the Marge glyph and one number. So the row is drawn into one image.
struct MenuBarItem: View {
    let label: MenuBarLabel

    var body: some View {
        if let image = Self.image(of: label) {
            Image(nsImage: image)
                .accessibilityLabel(label.spokenText)
        } else {
            label
        }
    }

    /// The label as an image for the status bar button.
    ///
    /// With a healthy fleet the image is a template, so it follows the menu bar's own
    /// color. A template has one color, and the degraded fleet count is red. That case
    /// gets a light and a dark drawing, and the image picks one each time it draws, so it
    /// still follows a menu bar that changes with the wallpaper or the appearance.
    @MainActor
    static func image(of label: MenuBarLabel) -> NSImage? {
        guard label.fleetHealth.isDegraded else {
            let image = render(label)
            image?.isTemplate = true
            return image
        }
        guard let light = render(label.foregroundStyle(.black)), let dark = render(label.foregroundStyle(.white))
        else { return nil }
        let image = NSImage(size: light.size, flipped: false) { rect in
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            (isDark ? dark : light).draw(in: rect)
            return true
        }
        image.cacheMode = .never
        return image
    }

    /// Draws a view at the sharpest scale of the connected screens.
    @MainActor
    private static func render(_ content: some View) -> NSImage? {
        let renderer = ImageRenderer(content: content)
        renderer.scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        return renderer.nsImage
    }
}
