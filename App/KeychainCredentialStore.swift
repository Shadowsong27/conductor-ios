import Foundation
import Security
import ConductorCore

enum KeychainCredentialStoreError: LocalizedError {
    case unexpectedStatus(OSStatus)
    case invalidData

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "status \(status)"
            return "Keychain error: \(message)."
        case .invalidData:
            return "The stored credentials could not be read from the Keychain."
        }
    }
}

final class KeychainCredentialStore: CredentialStore, @unchecked Sendable {
    private let service: String
    private let account: String
    private let lock = NSLock()

    init(
        service: String = "ConductorMobile.credentials",
        account: String = "server"
    ) {
        self.service = service
        self.account = account
    }

    func load() throws -> ServerCredentials? {
        lock.lock()
        defer { lock.unlock() }
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainCredentialStoreError.unexpectedStatus(status)
        }
        guard let data = item as? Data else {
            throw KeychainCredentialStoreError.invalidData
        }
        do {
            return try ConductorJSON.decoder().decode(ServerCredentials.self, from: data)
        } catch {
            throw KeychainCredentialStoreError.invalidData
        }
    }

    func save(_ credentials: ServerCredentials) throws {
        lock.lock()
        defer { lock.unlock() }
        let data: Data
        do {
            data = try ConductorJSON.encoder().encode(credentials)
        } catch {
            throw KeychainCredentialStoreError.invalidData
        }
        let query = baseQuery
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainCredentialStoreError.unexpectedStatus(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw KeychainCredentialStoreError.unexpectedStatus(updateStatus)
        }
    }

    func clear() throws {
        lock.lock()
        defer { lock.unlock() }
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainCredentialStoreError.unexpectedStatus(status)
        }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
