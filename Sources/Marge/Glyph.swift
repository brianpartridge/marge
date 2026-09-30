import AppKit
import SwiftUI

/// A small status image: a GitHub Octicon where one fits, else an SF Symbol.
enum Glyph: Equatable {
    /// An Octicon file name without the extension, for example `git-merge-16`.
    case octicon(String)
    /// An SF Symbol name.
    case symbol(String)
}

/// Draws a glyph as a template image, so `foregroundStyle` tints both kinds.
struct GlyphImage: View {
    let glyph: Glyph
    /// The side of an Octicon in points. An SF Symbol follows the font instead.
    var size: CGFloat = 12

    var body: some View {
        switch glyph {
        case .octicon(let name):
            if let image = Octicons.image(named: name, size: size) {
                Image(nsImage: image)
                    .renderingMode(.template)
            } else {
                Image(systemName: "questionmark.square.dashed")
            }
        case .symbol(let name):
            Image(systemName: name)
        }
    }
}

/// Loads the Octicons that ship with the app. `Scripts/fetch-octicons.sh` downloads them.
///
/// AppKit draws the SVG files as vectors, so one file serves every size.
@MainActor
enum Octicons {
    private struct Key: Hashable {
        let name: String
        let size: CGFloat
    }

    private static var cache: [Key: NSImage] = [:]

    /// The folder of SVG files: in the app bundle, else in the SwiftPM resource bundle beside the binary.
    ///
    /// `Bundle.module` is not used. It traps when the resource bundle is not where SwiftPM expects.
    private static let directory: URL? = {
        var candidates: [URL] = []
        if let resources = Bundle.main.resourceURL {
            candidates.append(resources.appending(path: "Octicons"))
        }
        if let folder = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent() {
            let bundle = folder.appending(path: "Marge_Marge.bundle")
            candidates.append(bundle.appending(path: "Octicons"))
            candidates.append(bundle.appending(path: "Contents/Resources/Octicons"))
        }
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }()

    /// A template image of the named Octicon with the given side, or nil when the file is missing.
    static func image(named name: String, size: CGFloat) -> NSImage? {
        let key = Key(name: name, size: size)
        if let cached = cache[key] {
            return cached
        }
        guard let url = directory?.appending(path: "\(name).svg"), let image = NSImage(contentsOf: url) else {
            if MenuDebug.enabled {
                print("Octicon \(name) is missing in \(directory?.path ?? "no icon folder")")
            }
            return nil
        }
        image.size = NSSize(width: size, height: size)
        image.isTemplate = true
        cache[key] = image
        return image
    }
}
