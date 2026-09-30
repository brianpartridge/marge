import MargeCore
import SwiftUI

/// The menu bar item: the Marge glyph, then a glyph and count for each non-empty section.
///
/// With no open pull requests only the Marge glyph shows.
struct MenuBarLabel: View {
    let rollup: Rollup

    var body: some View {
        HStack(spacing: 5) {
            GlyphImage(glyph: .octicon("git-merge-16"), size: 15)
            ForEach(ListSection.allCases, id: \.self) { section in
                let count = rollup.count(section)
                if count > 0 {
                    HStack(spacing: 2) {
                        GlyphImage(glyph: section.glyph, size: 14)
                        Text(String(count))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                }
            }
        }
    }
}
