import AppKit
import Foundation

/// Opens URLs from the menu in the default browser.
///
/// `MARGE_DRY_OPEN=1` prints the URL instead, so a scripted click can be checked
/// without a browser window.
@MainActor
enum Links {
    static let isDry = ProcessInfo.processInfo.environment["MARGE_DRY_OPEN"] == "1"

    static func open(_ url: URL) {
        if isDry {
            print("Marge: open \(url.absoluteString)")
            fflush(stdout)
            return
        }
        NSWorkspace.shared.open(url)
    }
}
