import Foundation

/// What the user chose and expects to find again after a restart. One value,
/// stored whole, shared by every theme and every screen mode.
public struct Preferences: Codable, Equatable, Sendable {
    public var soundEnabled: Bool
    /// 0...1.
    public var soundVolume: Double
    public var hapticEnabled: Bool
    /// The deck page last shown.
    public var currentPageID: String?

    public init(soundEnabled: Bool = true, soundVolume: Double = 0.6, hapticEnabled: Bool = true,
                currentPageID: String? = nil) {
        self.soundEnabled = soundEnabled
        self.soundVolume = soundVolume
        self.hapticEnabled = hapticEnabled
        self.currentPageID = currentPageID
    }

    // Fields added later decode to their defaults, so an old stored value
    // never resets the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = Preferences()
        soundEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? base.soundEnabled
        soundVolume = min(1, max(0, try c.decodeIfPresent(Double.self, forKey: .soundVolume) ?? base.soundVolume))
        hapticEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticEnabled) ?? base.hapticEnabled
        currentPageID = try c.decodeIfPresent(String.self, forKey: .currentPageID)
    }

    public static let storageKey = "preferences.v1"

    public static func decode(_ data: Data?) -> Preferences {
        guard let data, let value = try? JSONDecoder().decode(Preferences.self, from: data) else { return Preferences() }
        return value
    }

    public func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }
}

public enum ConnectionMode: String, Codable, Sendable {
    case unpaired, demo, paired
}

/// One reading of everything the screens show. Themes and modes draw from
/// this, so changing either never resets a value.
///
/// The optional fields are things the desktop does not report yet. nil
/// means unknown: draw nothing rather than "off".
public struct ControllerState: Equatable, Sendable {
    public var volume: Double = 0
    public var brightness: Double = 1
    public var muted: Bool?
    public var playing = false
    public var recording: Bool?
    public var cameraEnabled: Bool?
    public var focusMode: Bool?
    public var currentApp: String?
    public var trackTitle: String?
    public var timerSeconds: Double = 0
    public var timerRunning = false
    public var currentPageID: String?
    public var connected = false
    public var connectionMode: ConnectionMode = .unpaired
    public var activeTheme = ThemeID.fallback
    public var activeMode: DeckMode?
    public var isPro = false
    public var preferences = Preferences()

    public init() {}

    /// Whether the key for a toggle action should show as on. nil when the
    /// action is not a toggle or its state is not known.
    public func isActive(actionID: String) -> Bool? {
        switch actionID {
        case ActionID.mute: return muted
        case ActionID.playPause: return playing
        case ActionID.record: return recording
        case ActionID.cameraToggle: return cameraEnabled
        case ActionID.focusToggle: return focusMode
        case ActionID.timerToggle: return timerRunning
        default: return nil
        }
    }
}
