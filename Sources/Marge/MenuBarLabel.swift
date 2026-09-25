import MargeCore
import SwiftUI

/// The menu bar item. Shows a glyph for the most urgent phase and a badge count.
struct MenuBarLabel: View {
    let rollup: Rollup

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbolName)
            if let badge = rollup.badge {
                Text(badge)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
    }

    private var symbolName: String {
        switch rollup.headline {
        case nil, .draft: "arrow.triangle.merge"
        case .working, .waitingForReview: "arrow.triangle.merge"
        case .merging: "arrow.triangle.merge"
        case .readyToMerge: "checkmark.circle"
        case .blocked: "exclamationmark.triangle"
        case .needsSelfReview: "eye"
        }
    }
}
