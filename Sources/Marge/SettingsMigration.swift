import Foundation

/// Copies settings from an earlier bundle identifier on the first launch under a new one.
///
/// The identifier changed from `com.brianpartridge.Marge` to
/// `com.brianpartridge.MargeApp` because Notification Center kept an icon-less
/// record for the old one. Settings live in the defaults domain named after the
/// identifier, so they are copied across once.
enum SettingsMigration {
    static let previousIdentifiers = ["com.brianpartridge.Marge"]
    private static let doneKey = "migration.copiedFromPreviousIdentifier"

    static func migrateIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        defer { defaults.set(true, forKey: doneKey) }
        for identifier in previousIdentifiers where identifier != Bundle.main.bundleIdentifier {
            guard let old = defaults.persistentDomain(forName: identifier), !old.isEmpty else { continue }
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
            MenuDebug.log("copied \(old.count) settings from \(identifier)")
        }
    }
}
