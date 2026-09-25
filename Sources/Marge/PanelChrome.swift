import AppKit
import SwiftUI

/// The chrome of the list: an opaque window background with rounded corners and a
/// hairline border. `MenuView` draws it in both the pop-down and the floating panel.
///
/// The pop-down window carries its own dark backdrop under the view. A translucent
/// material on top of it looks darker there than in the clear panel window, so the
/// chrome is opaque and the two match in every appearance.
struct PanelChrome: ViewModifier {
    static let cornerRadius: CGFloat = 10

    func body(content: Content) -> some View {
        content
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
            )
    }
}

extension View {
    func panelChrome() -> some View {
        modifier(PanelChrome())
    }
}

/// An `NSVisualEffectView` for SwiftUI.
struct VisualEffect: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
    }
}
