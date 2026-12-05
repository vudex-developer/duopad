import Foundation
import Security
import DuoPadKit

/// Keeps the pairing (including the shared secret) in the Keychain.
enum PairingStore {
    private static let service = "app.duopad.pairing"
    private static let account = "desktop"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func save(_ info: PairingInfo) {
        guard let data = try? JSONEncoder().encode(info) else { return }
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func load() -> PairingInfo? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(PairingInfo.self, from: data)
    }

    static func clear() {
        SecItemDelete(query as CFDictionary)
    }
}
