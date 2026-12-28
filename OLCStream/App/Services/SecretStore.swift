import Foundation
import Security
import StreamCore

protocol SecretStore: Sendable {
    func secret(for id: UUID) throws -> SourceSecret?
    func save(_ secret: SourceSecret, for id: UUID) throws
    func delete(id: UUID)
    func deleteAll()
}

struct StorageError: Error {}

/// Önce Keychain'i kullanır. Yan yüklemede kullanılan bazı sertifikalar Keychain'e izin vermez,
/// o zaman bilgiyi telefon kilitliyken okunamayan ve yedeğe girmeyen bir dosyada saklar.
struct DeviceSecretStore: SecretStore {
    let keychain = KeychainStore()
    let files: LibraryStore

    func secret(for id: UUID) throws -> SourceSecret? {
        if let secret = try? keychain.secret(for: id) { return secret }
        return try files.secretFile(for: id).map { try JSONDecoder().decode(SourceSecret.self, from: $0) }
    }

    func save(_ secret: SourceSecret, for id: UUID) throws {
        do {
            try keychain.save(secret, for: id)
        } catch {
            try files.saveSecretFile(JSONEncoder().encode(secret), for: id)
        }
    }

    func delete(id: UUID) {
        keychain.delete(id: id)
        files.deleteFiles(for: id)
    }

    func deleteAll() {
        keychain.deleteAll()
    }

    /// Hesap dışındaki gizli metinler, örneğin otomatik yedeğin parolası.
    func text(for id: UUID) throws -> String? {
        let data = try (try? keychain.data(for: id)) ?? files.secretFile(for: id)
        return data.map { String(decoding: $0, as: UTF8.self) }
    }

    func saveText(_ text: String, for id: UUID) throws {
        let data = Data(text.utf8)
        do {
            try keychain.save(data, for: id)
        } catch {
            try files.saveSecretFile(data, for: id)
        }
    }
}

/// Hesap bilgilerini Keychain'de, yalnızca bu cihazda ve kilit açıkken okunacak biçimde saklar.
struct KeychainStore: SecretStore {
    private static let service = "OlcPlayer.kaynak"

    func secret(for id: UUID) throws -> SourceSecret? {
        try data(for: id).map { try JSONDecoder().decode(SourceSecret.self, from: $0) }
    }

    fileprivate func data(for id: UUID) throws -> Data? {
        var query = query(id: id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecSuccess:
            guard let data = result as? Data else { throw StorageError() }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw StorageError()
        }
    }

    func save(_ secret: SourceSecret, for id: UUID) throws {
        try save(JSONEncoder().encode(secret), for: id)
    }

    fileprivate func save(_ data: Data, for id: UUID) throws {
        delete(id: id)
        var attributes = query(id: id)
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else { throw StorageError() }
    }

    func delete(id: UUID) {
        SecItemDelete(query(id: id) as CFDictionary)
    }

    func deleteAll() {
        SecItemDelete(query(id: nil) as CFDictionary)
    }

    private func query(id: UUID?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
        ]
        if let id { query[kSecAttrAccount as String] = id.uuidString }
        return query
    }
}
