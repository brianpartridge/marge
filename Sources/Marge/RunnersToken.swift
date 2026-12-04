import Foundation
import LocalAuthentication
import MargeCore
import Security

/// The optional read-only token for GitHub's runner list.
///
/// `gh auth token` gives a classic token, and the organization runner list needs
/// `admin:org` on such a token. A fine-grained token with read access to the
/// organization's self-hosted runners works without admin rights. Marge uses it for
/// the runner list only. `MARGE_RUNNERS_TOKEN` overrides the store for a run.
///
/// The token is sealed with a key in the Secure Enclave that needs your presence:
/// Touch ID, or the login password as a fallback. Marge opens it once per launch and
/// keeps it in memory. The sealed token lives in Marge's Application Support folder,
/// as ciphertext only. A token that an earlier build kept in the login keychain moves
/// into the vault on first use.
@MainActor
enum RunnersTokenStore {
    static let vault = SecretVault(fileURL: vaultURL, keys: SecureEnclaveKeys())

    /// Where builds before the vault kept the token.
    static let keychainItem = KeychainItem(
        service: "com.brianpartridge.MargeApp", account: "github-runners-token", label: "Marge GitHub runners token")

    /// What went wrong on the last load or save, for the fleet status.
    private(set) static var lastProblem: String?

    /// The token opened or saved in this run, so Touch ID asks once.
    private static var cached: String?
    /// True after a failed or canceled prompt, so Marge does not ask again this run.
    private static var declined = false
    /// True without a terminal, such as a scripted `--dump`: no prompt, just the error.
    private static var headless = false

    static var vaultURL: URL {
        let manager = FileManager.default
        let fallback = manager.homeDirectoryForCurrentUser.appending(path: "Library/Application Support")
        let base = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fallback
        return base.appending(path: "Marge/runners-token.vault")
    }

    /// True when a token is saved. Never prompts.
    static var hasToken: Bool {
        cached != nil || vault.isSealed
    }

    /// The token from the environment or memory. Never opens the vault, so never prompts.
    /// The quota poll uses it once the fleet poll has opened the vault.
    static var openedToken: String? {
        if let override = ProcessInfo.processInfo.environment["MARGE_RUNNERS_TOKEN"] {
            return override.isEmpty ? nil : override
        }
        return cached
    }

    /// The token from the environment, memory, or the vault, or nil when there is none.
    ///
    /// Sample runs never touch the vault, so renders and probes do not prompt. The
    /// vault opens off the main thread, because the prompt blocks until answered.
    static func load() async -> String? {
        if let override = ProcessInfo.processInfo.environment["MARGE_RUNNERS_TOKEN"] {
            return override.isEmpty ? nil : override
        }
        guard !AppModel.wantsSample else { return nil }
        if let cached { return cached }
        guard !declined else { return nil }
        lastProblem = nil
        guard vault.isSealed else { return await migrateKeychainItem() }
        let vault = vault
        let interactive = !headless
        do {
            let token = try await offMain {
                let context = LAContext()
                context.localizedReason = "read the GitHub runners token"
                context.interactionNotAllowed = !interactive
                return try vault.open(context: context)
            }
            cached = token
            return token
        } catch {
            declined = true
            lastProblem = "Runners token: \(describe(error))"
            MenuDebug.log(lastProblem ?? "")
            return nil
        }
    }

    /// Seals the token. An empty token removes it.
    static func save(_ token: String) async {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        lastProblem = nil
        declined = false
        let vault = vault
        do {
            try await offMain {
                if trimmed.isEmpty {
                    try vault.remove()
                } else {
                    try vault.seal(trimmed)
                }
            }
            cached = trimmed.isEmpty ? nil : trimmed
        } catch {
            lastProblem = "Runners token: \(error.localizedDescription)"
            MenuDebug.log(lastProblem ?? "")
        }
    }

    /// Moves a token from the login keychain into the vault, then removes the keychain item.
    private static func migrateKeychainItem() async -> String? {
        let item = keychainItem
        let vault = vault
        do {
            guard let token = try await offMain({ try item.read() }), !token.isEmpty else { return nil }
            try await offMain {
                try vault.seal(token)
                try item.delete()
            }
            cached = token
            MenuDebug.log("runners token moved from the keychain into the vault")
            return token
        } catch {
            lastProblem = "Runners token: \(error.localizedDescription)"
            MenuDebug.log(lastProblem ?? "")
            return nil
        }
    }

    /// A short reason for the fleet status.
    private static func describe(_ error: any Error) -> String {
        if let laError = error as? LAError {
            switch laError.code {
            case .userCancel, .appCancel, .systemCancel: return "unlock canceled"
            case .notInteractive: return "Touch ID needs the app"
            default: break
            }
        }
        return error.localizedDescription
    }

    /// Runs vault work on a background thread.
    private static func offMain<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await Task.detached(priority: .utility) { try work() }.value
    }

    /// Stops prompts for a run without a terminal, such as a scripted `--dump`.
    static func disablePromptsWhenHeadless() {
        guard isatty(STDIN_FILENO) == 0 else { return }
        headless = true
        SecKeychainSetUserInteractionAllowed(false)
    }
}
