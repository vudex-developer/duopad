import Foundation

/// What the phone draws for one key. Carries no action: the phone only ever
/// sends a key id back, and the desktop decides what that id does.
public struct PadKey: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    /// SF Symbol name.
    public var symbol: String
    /// "#RRGGBB". Used by flat themes.
    public var tint: String
    /// How a skeuomorphic theme should colour the keycap. nil means a plain cap.
    public var emphasis: KeyEmphasis?
    /// true for a user-defined key beyond what the plan includes. The phone
    /// draws it dimmed and the desktop does not run it. Absent otherwise.
    public var locked: Bool?
    /// The id of a picture the desktop sent in an `icons` message (the
    /// icon of the app the key opens, or the website's own icon). The phone
    /// draws it in place of `symbol` when it has it. Only a content hash:
    /// the app or address stays on the desktop.
    public var image: String?

    public init(id: String = UUID().uuidString, title: String, symbol: String, tint: String = "#3A3A3C",
                emphasis: KeyEmphasis? = nil, locked: Bool? = nil, image: String? = nil) {
        self.locked = locked
        self.image = image
        self.id = id
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.emphasis = emphasis
    }
}

public enum KeyEmphasis: String, Codable, CaseIterable, Sendable {
    /// The theme's accent colour, for the one key that matters most.
    case accent
    /// The theme's second colour, for a "go" key such as play.
    case go
}

/// A continuous control (slider or dial), value 0...1.
public struct PadDial: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var symbol: String
    public var value: Double

    public init(id: String, title: String, symbol: String, value: Double = 0.5) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.value = value
    }
}

/// Keys are ordered by importance. Smaller postures show the first N keys,
/// so one ordered list serves the cover screen, the tabletop and the flat pad.
public struct PadPage: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var keys: [PadKey]

    public init(id: String = UUID().uuidString, title: String, keys: [PadKey]) {
        self.id = id
        self.title = title
        self.keys = keys
    }
}

public struct PadDeck: Codable, Hashable, Sendable {
    public var name: String
    public var pages: [PadPage]
    public var dials: [PadDial]
    /// Key id to action id ("media.playPause"), so the phone can show a
    /// toggle key as on. Names only: never the shortcut, app or link.
    public var actionIDs: [String: String]?

    public init(name: String, pages: [PadPage], dials: [PadDial] = [], actionIDs: [String: String]? = nil) {
        self.name = name
        self.pages = pages
        self.dials = dials
        self.actionIDs = actionIDs
    }

    public static let empty = PadDeck(name: "", pages: [])
}

// MARK: - Actions (stored on the desktop only)

public enum KeyModifier: String, Codable, CaseIterable, Sendable {
    case command, option, control, shift, function
}

public struct KeyChord: Codable, Hashable, Sendable {
    /// A key name such as "a", "1", "return", "space", "f5", "left".
    public var key: String
    public var modifiers: [KeyModifier]

    public init(_ key: String, _ modifiers: [KeyModifier] = []) {
        self.key = key
        self.modifiers = modifiers
    }
}

public enum MediaCommand: String, Codable, CaseIterable, Sendable {
    case playPause, next, previous, volumeUp, volumeDown, mute
}

public enum TimerCommand: String, Codable, CaseIterable, Sendable {
    case toggle, reset
}

/// OS-neutral description of what a key does, so a Windows companion can
/// read the same deck file later.
public enum KeyAction: Codable, Hashable, Sendable {
    case shortcut(KeyChord)
    case launchApp(bundleID: String)
    case openURL(String)
    case media(MediaCommand)
    case timer(TimerCommand)
    case none
}

/// One key plus its action. This is the desktop-side storage format.
public struct KeyBinding: Codable, Hashable, Identifiable, Sendable {
    public var key: PadKey
    public var action: KeyAction
    public var id: String { key.id }

    public init(key: PadKey, action: KeyAction) {
        self.key = key
        self.action = action
    }
}

public struct BoundPage: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var bindings: [KeyBinding]

    public init(id: String = UUID().uuidString, title: String, bindings: [KeyBinding]) {
        self.id = id
        self.title = title
        self.bindings = bindings
    }
}

public struct BoundDeck: Codable, Hashable, Sendable {
    public var name: String
    public var pages: [BoundPage]
    public var dials: [PadDial]

    public init(name: String, pages: [BoundPage], dials: [PadDial] = []) {
        self.name = name
        self.pages = pages
        self.dials = dials
    }

    /// The part of the deck that is safe to send to the phone.
    public var face: PadDeck {
        PadDeck(
            name: name,
            pages: pages.map { PadPage(id: $0.id, title: $0.title, keys: $0.bindings.map(\.key)) },
            dials: dials,
            actionIDs: actionIDs
        )
    }

    /// The face with the given keys marked as locked.
    public func face(locking locked: Set<String>) -> PadDeck {
        var deck = face
        guard !locked.isEmpty else { return deck }
        for p in deck.pages.indices {
            for k in deck.pages[p].keys.indices where locked.contains(deck.pages[p].keys[k].id) {
                deck.pages[p].keys[k].locked = true
            }
        }
        return deck
    }

    public func action(forKey id: String) -> KeyAction? {
        for page in pages {
            if let hit = page.bindings.first(where: { $0.id == id }) { return hit.action }
        }
        return nil
    }
}
