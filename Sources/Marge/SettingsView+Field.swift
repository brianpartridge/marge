import SwiftUI

/// The GitHub pane's text field helper, kept apart so the pane file stays short.
extension GitHubPane {
    /// A text field whose value is applied one second after the last keystroke, or on Return.
    /// The default action rebuilds the GitHub source.
    ///
    /// The source fields share `pendingApply`, so typing in one field and then another
    /// still rebuilds the source once. A field with its own action must pass its own
    /// `debounce`, or it cancels a pending rebuild for a source field.
    ///
    /// `AppStorage` saves every keystroke, so a field that only applied on Return left
    /// the running source on the old value when the window closed without Return.
    func settingField(
        _ title: String, text: Binding<String>, secure: Bool = false,
        debounce: Binding<Task<Void, Never>?>? = nil, apply: (() -> Void)? = nil
    ) -> some View {
        let pending = debounce ?? $pendingApply
        let run = {
            pending.wrappedValue?.cancel()
            pending.wrappedValue = nil
            if let apply {
                apply()
            } else {
                model.reconfigureSource()
            }
        }
        return Group {
            if secure {
                SecureField(title, text: text)
            } else {
                TextField(title, text: text)
            }
        }
        .onSubmit(run)
        .onChange(of: text.wrappedValue) {
            pending.wrappedValue?.cancel()
            pending.wrappedValue = Task {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                run()
            }
        }
    }
}
