import CryptoKit
import Foundation
import LocalAuthentication

/// A secret sealed for one private key: the key's own representation, the ephemeral
/// public key of the seal, and the ciphertext. Stored as JSON.
public struct SealedSecret: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public var version: Int
    /// The private key as its provider represents it. For the Secure Enclave, an
    /// encrypted blob only this Mac's enclave can load.
    public var keyBlob: Data
    public var ephemeralPublicKey: Data
    public var ciphertext: Data

    public init(version: Int = Self.currentVersion, keyBlob: Data, ephemeralPublicKey: Data, ciphertext: Data) {
        self.version = version
        self.keyBlob = keyBlob
        self.ephemeralPublicKey = ephemeralPublicKey
        self.ciphertext = ciphertext
    }
}

/// A P-256 key agreement private key, in software or in the Secure Enclave.
public protocol VaultPrivateKey {
    func sharedSecretFromKeyAgreement(with publicKeyShare: P256.KeyAgreement.PublicKey) throws -> SharedSecret
}

extension P256.KeyAgreement.PrivateKey: VaultPrivateKey {}
extension SecureEnclave.P256.KeyAgreement.PrivateKey: VaultPrivateKey {}

/// Makes and loads the private keys a vault seals with.
public protocol VaultKeyProvider: Sendable {
    /// A new key and the blob that loads it again.
    func makeKey() throws -> (blob: Data, publicKey: P256.KeyAgreement.PublicKey)
    /// The key behind `blob`. `context` carries the authentication the key may need.
    func loadKey(blob: Data, context: LAContext) throws -> any VaultPrivateKey
}

/// Keys in the Secure Enclave that need the user's presence: Touch ID, or the login
/// password as a fallback. Using one shows the system prompt with the context's reason.
public struct SecureEnclaveKeys: VaultKeyProvider {
    public init() {}

    public static var isAvailable: Bool { SecureEnclave.isAvailable }

    public func makeKey() throws -> (blob: Data, publicKey: P256.KeyAgreement.PublicKey) {
        var error: Unmanaged<CFError>?
        let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage, .userPresence], &error)
        guard let access else {
            throw SecretVaultError.accessControl(error.map { String(describing: $0.takeRetainedValue()) } ?? "")
        }
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
        return (key.dataRepresentation, key.publicKey)
    }

    public func loadKey(blob: Data, context: LAContext) throws -> any VaultPrivateKey {
        try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: blob, authenticationContext: context)
    }
}

/// Seals text for a public key and opens it with the private key: an ephemeral
/// P-256 agreement, HKDF, then AES-GCM.
public enum SecretBox {
    static let info = Data("Marge secret box v1".utf8)

    public static func seal(_ plaintext: Data, for recipient: P256.KeyAgreement.PublicKey) throws -> (
        ephemeralPublicKey: Data, ciphertext: Data
    ) {
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: recipient)
        let key = symmetricKey(from: shared, ephemeralPublicKey: ephemeral.publicKey.rawRepresentation)
        guard let combined = try AES.GCM.seal(plaintext, using: key).combined else {
            throw SecretVaultError.badFormat
        }
        return (ephemeral.publicKey.rawRepresentation, combined)
    }

    public static func open(ephemeralPublicKey: Data, ciphertext: Data, with key: any VaultPrivateKey) throws -> Data {
        let ephemeral = try P256.KeyAgreement.PublicKey(rawRepresentation: ephemeralPublicKey)
        let shared = try key.sharedSecretFromKeyAgreement(with: ephemeral)
        let symmetric = symmetricKey(from: shared, ephemeralPublicKey: ephemeralPublicKey)
        return try AES.GCM.open(AES.GCM.SealedBox(combined: ciphertext), using: symmetric)
    }

    private static func symmetricKey(from shared: SharedSecret, ephemeralPublicKey: Data) -> SymmetricKey {
        shared.hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: ephemeralPublicKey, sharedInfo: info, outputByteCount: 32)
    }
}

/// One secret in a file, sealed for a key the provider makes. The file holds
/// ciphertext and the key blob only, so it needs no keychain.
public struct SecretVault: Sendable {
    public let fileURL: URL
    public let keys: any VaultKeyProvider

    public init(fileURL: URL, keys: any VaultKeyProvider) {
        self.fileURL = fileURL
        self.keys = keys
    }

    /// True when a sealed secret is on disk. Never prompts.
    public var isSealed: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    /// Seals `text` with a new key and writes the file, readable by this user only.
    public func seal(_ text: String) throws {
        let (blob, publicKey) = try keys.makeKey()
        let (ephemeral, ciphertext) = try SecretBox.seal(Data(text.utf8), for: publicKey)
        let sealed = SealedSecret(keyBlob: blob, ephemeralPublicKey: ephemeral, ciphertext: ciphertext)
        let manager = FileManager.default
        let folder = fileURL.deletingLastPathComponent()
        try manager.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(sealed)
        try data.write(to: fileURL, options: [.atomic])
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    /// The secret, or nil when none is sealed. Loading the key may prompt through `context`.
    public func open(context: LAContext) throws -> String? {
        guard isSealed else { return nil }
        let sealed = try JSONDecoder().decode(SealedSecret.self, from: Data(contentsOf: fileURL))
        guard sealed.version == SealedSecret.currentVersion else {
            throw SecretVaultError.unsupportedVersion(sealed.version)
        }
        let key = try keys.loadKey(blob: sealed.keyBlob, context: context)
        let plaintext = try SecretBox.open(
            ephemeralPublicKey: sealed.ephemeralPublicKey, ciphertext: sealed.ciphertext, with: key)
        return String(decoding: plaintext, as: UTF8.self)
    }

    /// Removes the file. A missing file is not an error.
    public func remove() throws {
        guard isSealed else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}

public enum SecretVaultError: Error, LocalizedError, Equatable, Sendable {
    case accessControl(String)
    case badFormat
    case unsupportedVersion(Int)

    public var errorDescription: String? {
        switch self {
        case .accessControl(let detail): "Secure Enclave access control failed: \(detail)"
        case .badFormat: "The sealed secret has a bad format"
        case .unsupportedVersion(let version): "The sealed secret has unsupported version \(version)"
        }
    }
}
