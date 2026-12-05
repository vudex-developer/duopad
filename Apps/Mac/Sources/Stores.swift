import Foundation
import Security
import DuoPadKit

/// The deck, with its actions, lives only on the Mac.
enum DeckStore {
    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoPad", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("deck.json")
    }

    static func load() -> BoundDeck {
        guard let data = try? Data(contentsOf: fileURL),
              let deck = try? JSONDecoder().decode(BoundDeck.self, from: data) else { return DefaultDeck.mac }
        return deck
    }

    static func save(_ deck: BoundDeck) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(deck) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

enum SecretStore {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.duopad.companion",
         kSecAttrAccount as String: "pairing-secret"]
    }

    static func loadOrCreate() -> String {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data, let secret = String(data: data, encoding: .utf8), secret.count == 64 {
            return secret
        }
        return regenerate()
    }

    @discardableResult
    static func regenerate() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            bytes = Hex.decode(Handshake.randomHex(bytes: 32)) ?? bytes
        }
        let secret = Hex.encode(bytes)
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(secret.utf8)
        SecItemAdd(item as CFDictionary, nil)
        return secret
    }
}
