import AppKit
import SwiftUI

/// The look of the menu bar pop-down, drawn by the view so the floating panel matches it.
struct PanelChrome: ViewModifier {
    static let cornerRadius: CGFloat = 10

    func body(content: Content) -> some View {
        content
            .background(VisualEffect(material: .popover))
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
