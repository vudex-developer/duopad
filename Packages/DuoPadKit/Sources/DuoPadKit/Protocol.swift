import Foundation

public enum PadProtocol {
    public static let version = 1
    public static let bonjourType = "_duopad._tcp"
    public static let webSocketPath = "/pad"
}

/// Every message on the wire is `{"v":1,"type":"...","payload":{...}}`.
/// JSON over WebSocket text frames, with no OS-specific fields.
public enum PadMessage: Equatable, Sendable {
    // Pairing and session
    case hello(Hello)                 // phone -> desktop
    case challenge(Challenge)         // desktop -> phone
    case auth(Auth)                   // phone -> desktop
    case welcome(Welcome)             // desktop -> phone
    case reject(Reject)               // desktop -> phone
    // Deck sync
    case deck(PadDeck)                // desktop -> phone
    // Input
    case keyPress(KeyPress)           // phone -> desktop
    case dialChange(DialChange)       // phone -> desktop
    case tileAction(TileAction)       // phone -> desktop
    case plan(PlanReport)             // phone -> desktop, after welcome and on change
    // State
    case tiles(TileState)             // desktop -> phone
    case levels(AudioLevels)          // desktop -> phone, many times a second
    case keyResult(KeyResult)         // desktop -> phone, after a key press was handled
    case icons(KeyIcons)              // desktop -> phone, pictures named by PadKey.image

    public struct Hello: Codable, Equatable, Sendable {
        public var deviceID: String
        public var deviceName: String
        public var clientNonce: String
        public init(deviceID: String, deviceName: String, clientNonce: String) {
            self.deviceID = deviceID
            self.deviceName = deviceName
            self.clientNonce = clientNonce
        }
    }

    public struct Challenge: Codable, Equatable, Sendable {
        public var serverNonce: String
        /// Proves the desktop also knows the pairing secret.
        public var serverProof: String
        public init(serverNonce: String, serverProof: String) {
            self.serverNonce = serverNonce
            self.serverProof = serverProof
        }
    }

    public struct Auth: Codable, Equatable, Sendable {
        public var proof: String
        public init(proof: String) { self.proof = proof }
    }

    public struct Welcome: Codable, Equatable, Sendable {
        public var desktopName: String
        public var platform: String
        public init(desktopName: String, platform: String) {
            self.desktopName = desktopName
            self.platform = platform
        }
    }

    public struct Reject: Codable, Equatable, Sendable {
        public enum Reason: String, Codable, Sendable { case badProof, versionMismatch, notPaired }
        public var reason: Reason
        public init(reason: Reason) { self.reason = reason }
    }

    public struct KeyPress: Codable, Equatable, Sendable {
        public var keyID: String
        /// true when the key was held down rather than tapped. Absent for a tap,
        /// so older apps on either side keep working.
        public var held: Bool?
        public init(keyID: String, held: Bool? = nil) {
            self.keyID = keyID
            self.held = held
        }
    }

    public struct DialChange: Codable, Equatable, Sendable {
        public var dialID: String
        public var value: Double
        public init(dialID: String, value: Double) {
            self.dialID = dialID
            self.value = min(1, max(0, value))
        }
    }

    /// How a key press went on the desktop. `ok` is false when the key is
    /// unknown or the desktop could not carry the action out.
    /// Key pictures by id (PadKey.image), as PNG. Sent before a deck that
    /// names them; the phone keeps them, so each is sent once a connection.
    public struct KeyIcons: Codable, Equatable, Sendable {
        public var icons: [String: Data]
        public init(icons: [String: Data]) { self.icons = icons }
    }

    public struct KeyResult: Codable, Equatable, Sendable {
        public var keyID: String
        public var ok: Bool
        public init(keyID: String, ok: Bool) {
            self.keyID = keyID
            self.ok = ok
        }
    }

    /// What the phone's licence allows, so the desktop editor can apply the
    /// free plan's limit on user-defined keys. Older desktops ignore it.
    public struct PlanReport: Codable, Equatable, Sendable {
        public var isPro: Bool
        public init(isPro: Bool) { self.isPro = isPro }
    }

    public struct TileAction: Codable, Equatable, Sendable {
        public var timer: TimerCommand
        public init(timer: TimerCommand) { self.timer = timer }
    }
}

extension PadMessage: Codable {
    private enum Keys: String, CodingKey { case v, type, payload }

    private enum Kind: String, Codable {
        case hello, challenge, auth, welcome, reject, deck, keyPress, dialChange, tileAction, tiles, levels, keyResult, plan, icons
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let v = try c.decode(Int.self, forKey: .v)
        guard v == PadProtocol.version else {
            throw PadCodecError.unsupportedVersion(v)
        }
        switch try c.decode(Kind.self, forKey: .type) {
        case .hello: self = .hello(try c.decode(Hello.self, forKey: .payload))
        case .challenge: self = .challenge(try c.decode(Challenge.self, forKey: .payload))
        case .auth: self = .auth(try c.decode(Auth.self, forKey: .payload))
        case .welcome: self = .welcome(try c.decode(Welcome.self, forKey: .payload))
        case .reject: self = .reject(try c.decode(Reject.self, forKey: .payload))
        case .deck: self = .deck(try c.decode(PadDeck.self, forKey: .payload))
        case .keyPress: self = .keyPress(try c.decode(KeyPress.self, forKey: .payload))
        case .dialChange: self = .dialChange(try c.decode(DialChange.self, forKey: .payload))
        case .tileAction: self = .tileAction(try c.decode(TileAction.self, forKey: .payload))
        case .tiles: self = .tiles(try c.decode(TileState.self, forKey: .payload))
        case .levels: self = .levels(try c.decode(AudioLevels.self, forKey: .payload))
        case .keyResult: self = .keyResult(try c.decode(KeyResult.self, forKey: .payload))
        case .plan: self = .plan(try c.decode(PlanReport.self, forKey: .payload))
        case .icons: self = .icons(try c.decode(KeyIcons.self, forKey: .payload))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(PadProtocol.version, forKey: .v)
        switch self {
        case .hello(let p): try c.encode(Kind.hello, forKey: .type); try c.encode(p, forKey: .payload)
        case .challenge(let p): try c.encode(Kind.challenge, forKey: .type); try c.encode(p, forKey: .payload)
        case .auth(let p): try c.encode(Kind.auth, forKey: .type); try c.encode(p, forKey: .payload)
        case .welcome(let p): try c.encode(Kind.welcome, forKey: .type); try c.encode(p, forKey: .payload)
        case .reject(let p): try c.encode(Kind.reject, forKey: .type); try c.encode(p, forKey: .payload)
        case .deck(let p): try c.encode(Kind.deck, forKey: .type); try c.encode(p, forKey: .payload)
        case .keyPress(let p): try c.encode(Kind.keyPress, forKey: .type); try c.encode(p, forKey: .payload)
        case .dialChange(let p): try c.encode(Kind.dialChange, forKey: .type); try c.encode(p, forKey: .payload)
        case .tileAction(let p): try c.encode(Kind.tileAction, forKey: .type); try c.encode(p, forKey: .payload)
        case .tiles(let p): try c.encode(Kind.tiles, forKey: .type); try c.encode(p, forKey: .payload)
        case .levels(let p): try c.encode(Kind.levels, forKey: .type); try c.encode(p, forKey: .payload)
        case .keyResult(let p): try c.encode(Kind.keyResult, forKey: .type); try c.encode(p, forKey: .payload)
        case .plan(let p): try c.encode(Kind.plan, forKey: .type); try c.encode(p, forKey: .payload)
        case .icons(let p): try c.encode(Kind.icons, forKey: .type); try c.encode(p, forKey: .payload)
        }
    }
}

public enum PadCodecError: Error, Equatable {
    case unsupportedVersion(Int)
    case notUTF8
}

public enum PadCodec {
    public static func encode(_ message: PadMessage) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let text = String(data: try encoder.encode(message), encoding: .utf8) else {
            throw PadCodecError.notUTF8
        }
        return text
    }

    public static func decode(_ text: String) throws -> PadMessage {
        try JSONDecoder().decode(PadMessage.self, from: Data(text.utf8))
    }
}
