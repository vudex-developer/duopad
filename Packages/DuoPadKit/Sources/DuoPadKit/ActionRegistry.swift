import Foundation

/// Names for what a key does, independent of the shortcut or app behind it.
///
/// An action id is safe to send to the phone: it says "this key mutes", not
/// which keystroke does it. The keystroke, bundle id or URL stays in the
/// desktop's deck file.
public enum ActionID {
    public static let mute = "system.mute"
    public static let volume = "system.volume"
    public static let volumeUp = "system.volumeUp"
    public static let volumeDown = "system.volumeDown"
    public static let brightness = "system.brightness"
    public static let lock = "system.lock"
    public static let playPause = "media.playPause"
    public static let next = "media.next"
    public static let previous = "media.previous"
    public static let copy = "keyboard.copy"
    public static let paste = "keyboard.paste"
    public static let cut = "keyboard.cut"
    public static let undo = "keyboard.undo"
    public static let redo = "keyboard.redo"
    public static let save = "keyboard.save"
    /// Any other key chord.
    public static let shortcut = "keyboard.shortcut"
    public static let launchApp = "app.launch"
    public static let openURL = "url.open"
    public static let cameraToggle = "camera.toggle"
    public static let focusToggle = "focus.toggle"
    public static let record = "obs.record"
    public static let timerToggle = "timer.toggle"
    public static let timerReset = "timer.reset"
}

public struct ActionDescriptor: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    /// The part of the id before the dot.
    public var category: String
    /// True when the action switches something on and off, so its key can
    /// show an active state.
    public var isToggle: Bool

    public init(_ id: String, _ title: String, isToggle: Bool = false) {
        self.id = id
        self.title = title
        self.category = id.split(separator: ".").first.map(String.init) ?? id
        self.isToggle = isToggle
    }
}

public struct ActionRegistry: Sendable {
    public private(set) var descriptors: [ActionDescriptor]

    public init(_ descriptors: [ActionDescriptor]) {
        self.descriptors = descriptors
    }

    public mutating func register(_ descriptor: ActionDescriptor) {
        if let index = descriptors.firstIndex(where: { $0.id == descriptor.id }) {
            descriptors[index] = descriptor
        } else {
            descriptors.append(descriptor)
        }
    }

    public func descriptor(for id: String) -> ActionDescriptor? {
        descriptors.first { $0.id == id }
    }

    public static let standard = ActionRegistry([
        ActionDescriptor(ActionID.mute, "Mute", isToggle: true),
        ActionDescriptor(ActionID.volume, "Volume"),
        ActionDescriptor(ActionID.volumeUp, "Volume Up"),
        ActionDescriptor(ActionID.volumeDown, "Volume Down"),
        ActionDescriptor(ActionID.brightness, "Brightness"),
        ActionDescriptor(ActionID.lock, "Lock Screen"),
        ActionDescriptor(ActionID.playPause, "Play / Pause", isToggle: true),
        ActionDescriptor(ActionID.next, "Next Track"),
        ActionDescriptor(ActionID.previous, "Previous Track"),
        ActionDescriptor(ActionID.copy, "Copy"),
        ActionDescriptor(ActionID.paste, "Paste"),
        ActionDescriptor(ActionID.cut, "Cut"),
        ActionDescriptor(ActionID.undo, "Undo"),
        ActionDescriptor(ActionID.redo, "Redo"),
        ActionDescriptor(ActionID.save, "Save"),
        ActionDescriptor(ActionID.shortcut, "Keyboard Shortcut"),
        ActionDescriptor(ActionID.launchApp, "Open App"),
        ActionDescriptor(ActionID.openURL, "Open Link"),
        ActionDescriptor(ActionID.cameraToggle, "Camera", isToggle: true),
        ActionDescriptor(ActionID.focusToggle, "Focus", isToggle: true),
        ActionDescriptor(ActionID.record, "Record", isToggle: true),
        ActionDescriptor(ActionID.timerToggle, "Timer", isToggle: true),
        ActionDescriptor(ActionID.timerReset, "Reset Timer"),
    ])
}

extension KeyAction {
    /// The action id for this action, or nil for a key that does nothing.
    public var actionID: String? {
        switch self {
        case .none:
            return nil
        case .launchApp:
            return ActionID.launchApp
        case .openURL:
            return ActionID.openURL
        case .timer(let command):
            return command == .toggle ? ActionID.timerToggle : ActionID.timerReset
        case .media(let command):
            switch command {
            case .playPause: return ActionID.playPause
            case .next: return ActionID.next
            case .previous: return ActionID.previous
            case .volumeUp: return ActionID.volumeUp
            case .volumeDown: return ActionID.volumeDown
            case .mute: return ActionID.mute
            }
        case .shortcut(let chord):
            let mods = Set(chord.modifiers)
            if mods == [.command] {
                switch chord.key {
                case "c": return ActionID.copy
                case "v": return ActionID.paste
                case "x": return ActionID.cut
                case "z": return ActionID.undo
                case "s": return ActionID.save
                default: break
                }
            }
            if mods == [.command, .shift], chord.key == "z" { return ActionID.redo }
            if mods == [.command, .control], chord.key == "q" { return ActionID.lock }
            return ActionID.shortcut
        }
    }
}

extension BoundDeck {
    /// Key id to action id for every key that does something.
    public var actionIDs: [String: String] {
        var map: [String: String] = [:]
        for page in pages {
            for binding in page.bindings {
                if let id = binding.action.actionID { map[binding.id] = id }
            }
        }
        return map
    }
}

/// One line of the action log: what was asked for and how it went.
public struct ActionEvent: Equatable, Identifiable, Sendable {
    public enum Outcome: String, Sendable {
        /// Demo mode: nothing was sent anywhere.
        case demo
        /// Sent to the desktop, no answer yet.
        case sent
        case success
        case failure
        /// Not sent because there is no link.
        case offline
    }

    public var id: Int
    public var date: Date
    public var keyID: String
    public var actionID: String?
    public var outcome: Outcome

    public init(id: Int, date: Date, keyID: String, actionID: String?, outcome: Outcome) {
        self.id = id
        self.date = date
        self.keyID = keyID
        self.actionID = actionID
        self.outcome = outcome
    }
}

/// The most recent actions, newest last. A debugging aid, not history.
public struct ActionLog: Equatable, Sendable {
    public private(set) var events: [ActionEvent] = []
    public let capacity: Int
    private var nextID = 0

    public init(capacity: Int = 50) {
        self.capacity = max(1, capacity)
    }

    public mutating func record(keyID: String, actionID: String?, outcome: ActionEvent.Outcome, at date: Date = Date()) {
        events.append(ActionEvent(id: nextID, date: date, keyID: keyID, actionID: actionID, outcome: outcome))
        nextID += 1
        if events.count > capacity { events.removeFirst(events.count - capacity) }
    }

    /// Settles the newest unanswered entry for a key.
    public mutating func resolve(keyID: String, ok: Bool) {
        guard let index = events.lastIndex(where: { $0.keyID == keyID && $0.outcome == .sent }) else { return }
        events[index].outcome = ok ? .success : .failure
    }
}
