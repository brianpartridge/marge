import Foundation
import Testing

@testable import MargeCore

@Suite("Keychain")
struct KeychainTests {
    /// Uses a service name of its own, so the test never touches Marge's real item.
    @Test func writesReadsUpdatesAndDeletesAnItem() throws {
        let item = KeychainItem(
            service: "com.brianpartridge.marge.tests.\(UUID().uuidString)", account: "token", label: "Marge test item")
        defer { try? item.delete() }
        #expect(try item.read() == nil)
        try item.write("first")
        #expect(try item.read() == "first")
        try item.write("second")
        #expect(try item.read() == "second")
        try item.delete()
        #expect(try item.read() == nil)
        try item.delete()
    }

    @Test func errorNamesTheStatus() {
        #expect(KeychainError(status: errSecItemNotFound).errorDescription?.hasPrefix("Keychain: ") == true)
    }
}
