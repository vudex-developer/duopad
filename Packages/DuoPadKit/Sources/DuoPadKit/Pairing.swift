import Foundation

/// What the desktop shows as a QR code. The secret travels only through the
/// camera (or a paste), never over the network.
public struct PairingInfo: Codable, Equatable, Sendable {
    public var serviceName: String
    public var host: String
    public var port: Int
    /// 32 random bytes, hex.
    public var secret: String
    public var desktopName: String

    public init(serviceName: String, host: String, port: Int, secret: String, desktopName: String) {
        self.serviceName = serviceName
        self.host = host
        self.port = port
        self.secret = secret
        self.desktopName = desktopName
    }

    public static let scheme = "duopad"

    public var url: URL {
        var c = URLComponents()
        c.scheme = Self.scheme
        c.host = "pair"
        c.queryItems = [
            URLQueryItem(name: "v", value: String(PadProtocol.version)),
            URLQueryItem(name: "s", value: serviceName),
            URLQueryItem(name: "h", value: host),
            URLQueryItem(name: "p", value: String(port)),
            URLQueryItem(name: "k", value: secret),
            URLQueryItem(name: "n", value: desktopName),
        ]
        return c.url!
    }

    public init?(url: URL) {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme == Self.scheme, c.host == "pair" else { return nil }
        var items: [String: String] = [:]
        for item in c.queryItems ?? [] { items[item.name] = item.value }
        guard items["v"] == String(PadProtocol.version),
              let service = items["s"], !service.isEmpty,
              let host = items["h"], !host.isEmpty,
              let port = items["p"].flatMap(Int.init), (1...65535).contains(port),
              let secret = items["k"], secret.count == 64, Hex.decode(secret) != nil
        else { return nil }
        self.init(serviceName: service, host: host, port: port, secret: secret,
                  desktopName: items["n"] ?? service)
    }

    public init?(string: String) {
        guard let url = URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        self.init(url: url)
    }
}

public enum Hex {
    public static func encode(_ bytes: [UInt8]) -> String {
        let digits = Array("0123456789abcdef")
        var out = ""
        out.reserveCapacity(bytes.count * 2)
        for b in bytes {
            out.append(digits[Int(b >> 4)])
            out.append(digits[Int(b & 0x0f)])
        }
        return out
    }

    public static func decode(_ string: String) -> [UInt8]? {
        let chars = Array(string.utf8)
        guard chars.count % 2 == 0 else { return nil }
        func nibble(_ c: UInt8) -> UInt8? {
            switch c {
            case 48...57: return c - 48
            case 97...102: return c - 87
            case 65...70: return c - 55
            default: return nil
            }
        }
        var out: [UInt8] = []
        out.reserveCapacity(chars.count / 2)
        for i in stride(from: 0, to: chars.count, by: 2) {
            guard let hi = nibble(chars[i]), let lo = nibble(chars[i + 1]) else { return nil }
            out.append(hi << 4 | lo)
        }
        return out
    }
}

/// Mutual challenge and response over the pairing secret.
public enum Handshake {
    public static func randomHex(bytes count: Int) -> String {
        var rng = SystemRandomNumberGenerator()
        return Hex.encode((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &rng) })
    }

    public static func serverProof(secret: String, clientNonce: String) -> String {
        proof(secret: secret, label: "duopad-server", nonce: clientNonce)
    }

    public static func clientProof(secret: String, serverNonce: String) -> String {
        proof(secret: secret, label: "duopad-client", nonce: serverNonce)
    }

    private static func proof(secret: String, label: String, nonce: String) -> String {
        let key = Hex.decode(secret) ?? Array(secret.utf8)
        return Hex.encode(HMACSHA256.authenticate(Array("\(label):\(nonce)".utf8), key: key))
    }

    /// Compares without leaking where the first difference is.
    public static func matches(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<x.count { diff |= x[i] ^ y[i] }
        return diff == 0
    }
}
