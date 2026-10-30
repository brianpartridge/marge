import CryptoKit
import Foundation
import LocalAuthentication
import Testing

@testable import MargeCore

/// Keys in software stand in for the Secure Enclave, which tests cannot reach.
struct SoftwareKeys: VaultKeyProvider {
    func makeKey() throws -> (blob: Data, publicKey: P256.KeyAgreement.PublicKey) {
        let key = P256.KeyAgreement.PrivateKey()
        return (key.rawRepresentation, key.publicKey)
    }

    func loadKey(blob: Data, context: LAContext) throws -> any VaultPrivateKey {
        try P256.KeyAgreement.PrivateKey(rawRepresentation: blob)
    }
}

@Suite("Secret box")
struct SecretBoxTests {
    @Test func opensWhatItSealed() throws {
        let key = P256.KeyAgreement.PrivateKey()
        let sealed = try SecretBox.seal(Data("ghp_token".utf8), for: key.publicKey)
        let opened = try SecretBox.open(
            ephemeralPublicKey: sealed.ephemeralPublicKey, ciphertext: sealed.ciphertext, with: key)
        #expect(String(decoding: opened, as: UTF8.self) == "ghp_token")
    }

    @Test func eachSealUsesANewEphemeralKey() throws {
        let key = P256.KeyAgreement.PrivateKey()
        let first = try SecretBox.seal(Data("same".utf8), for: key.publicKey)
        let second = try SecretBox.seal(Data("same".utf8), for: key.publicKey)
        #expect(first.ephemeralPublicKey != second.ephemeralPublicKey)
        #expect(first.ciphertext != second.ciphertext)
    }

    @Test func anotherKeyCannotOpenIt() throws {
        let key = P256.KeyAgreement.PrivateKey()
        let sealed = try SecretBox.seal(Data("secret".utf8), for: key.publicKey)
        #expect(throws: (any Error).self) {
            try SecretBox.open(
                ephemeralPublicKey: sealed.ephemeralPublicKey, ciphertext: sealed.ciphertext,
                with: P256.KeyAgreement.PrivateKey())
        }
    }

    @Test func aChangedByteIsRejected() throws {
        let key = P256.KeyAgreement.PrivateKey()
        let sealed = try SecretBox.seal(Data("secret".utf8), for: key.publicKey)
        var tampered = sealed.ciphertext
        tampered[tampered.count - 1] ^= 0x01
        #expect(throws: (any Error).self) {
            try SecretBox.open(ephemeralPublicKey: sealed.ephemeralPublicKey, ciphertext: tampered, with: key)
        }
    }
}

@Suite("Secret vault")
struct SecretVaultTests {
    private func makeVault() -> SecretVault {
        let folder = FileManager.default.temporaryDirectory.appending(path: "marge-vault-\(UUID().uuidString)")
        return SecretVault(fileURL: folder.appending(path: "runners-token.vault"), keys: SoftwareKeys())
    }

    @Test func sealsOpensAndRemoves() throws {
        let vault = makeVault()
        defer { try? FileManager.default.removeItem(at: vault.fileURL.deletingLastPathComponent()) }
        #expect(!vault.isSealed)
        #expect(try vault.open(context: LAContext()) == nil)
        try vault.seal("ghp_token")
        #expect(vault.isSealed)
        #expect(try vault.open(context: LAContext()) == "ghp_token")
        try vault.seal("ghp_newer")
        #expect(try vault.open(context: LAContext()) == "ghp_newer")
        try vault.remove()
        #expect(!vault.isSealed)
        try vault.remove()
    }

    @Test func theFileIsReadableByItsOwnerOnly() throws {
        let vault = makeVault()
        defer { try? FileManager.default.removeItem(at: vault.fileURL.deletingLastPathComponent()) }
        try vault.seal("ghp_token")
        let attributes = try FileManager.default.attributesOfItem(atPath: vault.fileURL.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        let text = String(decoding: try Data(contentsOf: vault.fileURL), as: UTF8.self)
        #expect(!text.contains("ghp_token"))
    }

    @Test func anUnknownVersionIsRefused() throws {
        let vault = makeVault()
        defer { try? FileManager.default.removeItem(at: vault.fileURL.deletingLastPathComponent()) }
        try vault.seal("ghp_token")
        var sealed = try JSONDecoder().decode(SealedSecret.self, from: Data(contentsOf: vault.fileURL))
        sealed.version = 9
        try JSONEncoder().encode(sealed).write(to: vault.fileURL)
        #expect(throws: SecretVaultError.unsupportedVersion(9)) {
            try vault.open(context: LAContext())
        }
    }

    @Test func sealedSecretRoundTripsThroughJSON() throws {
        let sealed = SealedSecret(keyBlob: Data([1, 2]), ephemeralPublicKey: Data([3]), ciphertext: Data([4, 5, 6]))
        let decoded = try JSONDecoder().decode(SealedSecret.self, from: JSONEncoder().encode(sealed))
        #expect(decoded == sealed)
        #expect(decoded.version == SealedSecret.currentVersion)
    }
}
