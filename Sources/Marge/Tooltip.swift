import SwiftUI

/// A hover tooltip drawn inside the SwiftUI view tree.
///
/// Native `.help` tooltips depend on the window being key, which a menu bar panel is
/// not, so they do not appear there. Each badge reports its text and bounds while
/// hovered, and the root view draws one bubble above it, clamped to the window.
struct TooltipInfo {
    let text: String
    let anchor: Anchor<CGRect>
}

struct TooltipPreferenceKey: PreferenceKey {
    static let defaultValue: TooltipInfo? = nil

    static func reduce(value: inout TooltipInfo?, nextValue: () -> TooltipInfo?) {
        if let next = nextValue() {
            value = next
        }
    }
}

struct TooltipModifier: ViewModifier {
    let text: String
    @State private var hovering = false

    private var shown: Bool {
        hovering || MenuDebug.forcedTooltip.map { text.hasPrefix($0) } ?? false
    }

    func body(content: Content) -> some View {
        content
            .onHover { hovering = $0 }
            .anchorPreference(key: TooltipPreferenceKey.self, value: .bounds) { anchor in
                shown ? TooltipInfo(text: text, anchor: anchor) : nil
            }
            .help(text)
    }
}

/// Draws the hovered tooltip above its badge.
struct TooltipHostModifier: ViewModifier {
    @State private var bubbleSize: CGSize = .zero

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(TooltipPreferenceKey.self) { info in
            GeometryReader { proxy in
                if let info {
                    let rect = proxy[info.anchor]
                    // swiftlint:disable:next redundant_discardable_let
                    let _ = MenuDebug.log("tooltip '\(info.text)' at \(rect) bubble=\(bubbleSize)")
                    TooltipBubble(text: info.text)
                        .onGeometryChange(for: CGSize.self) {
                            $0.size
                        } action: {
                            bubbleSize = $0
                        }
                        .position(position(for: rect, in: proxy.size))
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func position(for rect: CGRect, in container: CGSize) -> CGPoint {
        let margin: CGFloat = 8
        let gap: CGFloat = 6
        let halfWidth = bubbleSize.width / 2
        let centerX = min(max(rect.midX, halfWidth + margin), container.width - halfWidth - margin)
        let above = rect.minY - gap - bubbleSize.height / 2
        let fitsAbove = above - bubbleSize.height / 2 >= margin
        let centerY = fitsAbove ? above : rect.maxY + gap + bubbleSize.height / 2
        return CGPoint(x: centerX, y: centerY)
    }
}

struct TooltipBubble: View {
    let text: String

    /// Longer texts wrap at a fixed width. Shorter ones fit their content.
    private static let wrapThreshold = 56
    private static let wrapWidth: CGFloat = 320

    var body: some View {
        label
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
    }

    @ViewBuilder
    private var label: some View {
        if text.count > Self.wrapThreshold {
            Text(text)
                .multilineTextAlignment(.leading)
                .frame(width: Self.wrapWidth, alignment: .leading)
        } else {
            Text(text)
                .multilineTextAlignment(.leading)
                .fixedSize()
        }
    }
}

extension View {
    /// Shows `text` in a bubble while the pointer is over the view.
    func tooltip(_ text: String) -> some View {
        modifier(TooltipModifier(text: text))
    }

    /// Hosts the tooltip bubble. Apply once, on the root of the menu.
    func tooltipHost() -> some View {
        modifier(TooltipHostModifier())
    }
}
