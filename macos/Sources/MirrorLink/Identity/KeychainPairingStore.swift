import Foundation
import Security

/// Keeps the pairing in the login keychain, as two generic passwords.
///
/// macOS can show a dialog when a program with another signature reads these items. So no test,
/// script or command line tool may use this type: they use `MemoryPairingStore`.
public actor KeychainPairingStore: PairingStore {
    public struct Failure: Error, Equatable, LocalizedError {
        let action: String
        let status: OSStatus

        public var errorDescription: String? {
            let reason = SecCopyErrorMessageString(status, nil) as String? ?? "unknown error"
            return "The keychain did not \(action) Mirror's pairing: \(reason) (\(status)). Unlock the login keychain in Keychain Access and try again."
        }
    }

    private static let identityAccount = "mac-identity"
    private static let phoneAccount = "paired-phone"
    private let service: String

    public init(service: String = "dev.mirror.link") {
        self.service = service
    }

    public func identity() throws -> MacIdentity? { try read(Self.identityAccount) }
    public func save(_ identity: MacIdentity) throws { try write(identity, Self.identityAccount) }
    public func phone() throws -> PairedPhone? { try read(Self.phoneAccount) }

    public func save(_ phone: PairedPhone?) throws {
        guard let phone else { return try delete(Self.phoneAccount) }
        try write(phone, Self.phoneAccount)
    }

    private func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    private func read<Value: Decodable>(_ account: String) throws -> Value? {
        var query = query(account)
        query[kSecReturnData] = true
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = found as? Data else { throw Failure(action: "read", status: status) }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    private func write(_ value: some Encodable, _ account: String) throws {
        let data = try JSONEncoder().encode(value)
        var status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(account)
            item[kSecValueData] = data
            item[kSecAttrLabel] = "Mirror pairing"
            // Never part of iCloud Keychain.
            item[kSecAttrSynchronizable] = false
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(action: "save", status: status) }
    }

    private func delete(_ account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(action: "delete", status: status) }
    }
}
