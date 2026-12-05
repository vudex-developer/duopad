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
        return englishDefaults(deck)
    }

    /// The first builds shipped Korean names for the built-in keys and
    /// pages. A saved deck that still carries one gets the English name.
    /// Names the user typed for their own keys are left alone.
    static func englishDefaults(_ deck: BoundDeck) -> BoundDeck {
        func hasHangul(_ text: String) -> Bool {
            text.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }
        }
        var titles: [String: String] = [:]
        for page in DefaultDeck.mac.pages {
            titles[page.id] = page.title
            for binding in page.bindings { titles[binding.key.id] = binding.key.title }
        }
        for dial in DefaultDeck.mac.dials { titles[dial.id] = dial.title }
        var deck = deck
        if hasHangul(deck.name) { deck.name = DefaultDeck.mac.name }
        for p in deck.pages.indices {
            if hasHangul(deck.pages[p].title), let title = titles[deck.pages[p].id] { deck.pages[p].title = title }
            for b in deck.pages[p].bindings.indices {
                let key = deck.pages[p].bindings[b].key
                if hasHangul(key.title), let title = titles[key.id] { deck.pages[p].bindings[b].key.title = title }
            }
        }
        for d in deck.dials.indices {
            if hasHangul(deck.dials[d].title), let title = titles[deck.dials[d].id] { deck.dials[d].title = title }
        }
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
        #if DEBUG
        // An unsigned build is a new program to the keychain every time it
        // is rebuilt, and the keychain's question stops it starting. For a
        // test run, DUOPAD_EPHEMERAL_SECRET=1 uses a secret that lives only
        // in memory and leaves the keychain alone.
        if ProcessInfo.processInfo.environment["DUOPAD_EPHEMERAL_SECRET"] == "1" {
            return Handshake.randomHex(bytes: 32)
        }
        #endif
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
