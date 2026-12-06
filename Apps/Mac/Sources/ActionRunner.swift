import AppKit
import Carbon.HIToolbox
import DuoPadKit

/// One serial queue for the scripts that read or set state in the
/// background (status poll, volume), so they never run on the main thread,
/// where key presses are handled, and never two at once.
enum AppleScriptQueue {
    static let shared = DispatchQueue(label: "app.duopad.mac.applescript", qos: .userInitiated)
}

/// Turns an OS-neutral `KeyAction` into something macOS does.
/// Sending keystrokes to other apps needs the Accessibility permission.
@MainActor
final class ActionRunner {
    /// Returns false when the action could not be carried out: no
    /// Accessibility permission for keystrokes, an unknown key name, an app
    /// that is not installed, or a link that is not a web address.
    @discardableResult
    func run(_ action: KeyAction) -> Bool {
        switch action {
        case .shortcut(let chord):
            return press(chord)
        case .launchApp(let bundleID):
            return launch(bundleID)
        case .openURL(let string):
            guard let url = URL(string: string), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
                return false
            }
            return NSWorkspace.shared.open(url)
        case .media(.mute):
            // Set directly, so it does not depend on the Accessibility
            // permission and the result is known. The key is the fallback.
            return toggleMute() ?? media(.mute)
        case .media(let command) where command == .next || command == .previous || command == .playPause:
            return mediaForFrontApp(command)
        case .media(let command):
            return media(command)
        case .timer, .none:
            return true
        }
    }

    // MARK: Shortcuts

    private func press(_ chord: KeyChord) -> Bool {
        let key = chord.key.lowercased()
        // Mission Control ignores a synthetic Control-Up on many setups, so
        // it is opened as the system app it also is.
        if key == "up", chord.modifiers == [.control],
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.exposelauncher") {
            return NSWorkspace.shared.open(url)
        }
        // Without the Accessibility permission the system drops the events.
        guard AXIsProcessTrusted(), let code = Self.keyCodes[key] else { return false }
        var flags: CGEventFlags = []
        // Real arrow keys carry these two flags. Without them the system
        // shortcuts bound to arrows (Spaces, Mission Control) do not fire.
        if ["up", "down", "left", "right"].contains(key) {
            flags.insert([.maskSecondaryFn, .maskNumericPad])
        }
        for modifier in chord.modifiers {
            switch modifier {
            case .command: flags.insert(.maskCommand)
            case .option: flags.insert(.maskAlternate)
            case .control: flags.insert(.maskControl)
            case .shift: flags.insert(.maskShift)
            case .function: flags.insert(.maskSecondaryFn)
            }
        }
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
        return true
    }

    private func launch(_ bundleID: String) -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    // MARK: Media keys

    private func media(_ command: MediaCommand) -> Bool {
        // Without the Accessibility permission the system drops the events.
        guard AXIsProcessTrusted() else { return false }
        let key: Int32
        switch command {
        case .playPause: key = NX_KEYTYPE_PLAY
        case .next: key = NX_KEYTYPE_NEXT
        case .previous: key = NX_KEYTYPE_PREVIOUS
        case .volumeUp: key = NX_KEYTYPE_SOUND_UP
        case .volumeDown: key = NX_KEYTYPE_SOUND_DOWN
        case .mute: key = NX_KEYTYPE_MUTE
        }
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((key << 16) | ((down ? 0xa : 0xb) << 8))
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                           timestamp: 0, windowNumber: 0, context: nil,
                                           subtype: 8, data1: data1, data2: -1)
            guard let cgEvent = event?.cgEvent else { return false }
            cgEvent.post(tap: .cghidEventTap)
        }
        return true
    }

    /// Play, Prev and Next go to the app in front first, so the user picks
    /// the player by bringing it forward (an app key, then Play):
    /// - Music or Spotify in front: that app is told directly.
    /// - YouTube in front (its web app, or a browser showing it): YouTube's
    ///   own playlist shortcuts, Shift-N and Shift-P; play/pause stays the
    ///   media key, which reaches the page.
    /// - Anything else: a running Music or Spotify for Prev/Next, then the
    ///   media key. Synthetic next/previous media keys do nothing on
    ///   current macOS (tested with Music and YouTube).
    private func mediaForFrontApp(_ command: MediaCommand) -> Bool {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        if let player = Self.playerNames[front] {
            let verb: String
            switch command {
            case .next: verb = "next track"
            case .previous: verb = "previous track"
            default: verb = "playpause"
            }
            AppleScriptQueue.shared.async {
                NSAppleScript(source: "with timeout of 2 seconds\ntell application \"\(player)\" to \(verb)\nend timeout")?
                    .executeAndReturnError(nil)
            }
            return true
        }
        if command == .playPause { return media(command) }
        if isYouTubeInFront() {
            return press(KeyChord(command == .next ? "n" : "p", [.shift]))
        }
        return skipTrack(forward: command == .next) ?? media(command)
    }

    /// YouTube as its own app (a web app made by Chrome or Safari) or a
    /// browser whose front window is a YouTube page. Anything else does not
    /// get Shift-N/Shift-P, which would type into a text field.
    private func isYouTubeInFront() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        let id = app.bundleIdentifier ?? ""
        let webApp = id.hasPrefix("com.google.Chrome.app.") || id.hasPrefix("com.apple.Safari.WebApp")
            || id.hasPrefix("com.microsoft.edgemac.app.")
        if webApp, app.localizedName?.localizedCaseInsensitiveContains("YouTube") == true { return true }
        guard webApp || Self.browsers.contains(id) else { return false }
        return Self.frontWindowTitle(pid: app.processIdentifier)?.localizedCaseInsensitiveContains("YouTube") == true
    }

    /// Needs the Accessibility permission, which shortcut keys need anyway.
    private static func frontWindowTitle(pid: pid_t) -> String? {
        let element = AXUIElementCreateApplication(pid)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success
        else { return nil }
        return title as? String
    }

    private static let playerNames = ["com.apple.Music": "Music", "com.spotify.client": "Spotify"]
    private static let browsers: Set<String> = [
        "com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser", "com.microsoft.edgemac",
        "org.mozilla.firefox", "com.brave.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
    ]

    /// Next or previous track in Music or Spotify, preferring the one that
    /// is playing. Never launches a player. nil when neither is running.
    /// The scripts run in the background so the next key press does not
    /// wait for a slow player; the result is taken as done once a player
    /// is running.
    private func skipTrack(forward: Bool) -> Bool? {
        let players = [("com.apple.Music", "Music"), ("com.spotify.client", "Spotify")]
        let running = players.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.0).isEmpty }.map(\.1)
        guard !running.isEmpty else { return nil }
        let verb = forward ? "next track" : "previous track"
        AppleScriptQueue.shared.async {
            func playing(_ name: String) -> Bool {
                let source = "with timeout of 2 seconds\ntell application \"\(name)\" to return (player state is playing) as text\nend timeout"
                return NSAppleScript(source: source)?.executeAndReturnError(nil).stringValue == "true"
            }
            let name = running.count == 1 ? running[0] : (running.first(where: playing) ?? running[0])
            NSAppleScript(source: "with timeout of 2 seconds\ntell application \"\(name)\" to \(verb)\nend timeout")?
                .executeAndReturnError(nil)
        }
        return true
    }

    // MARK: Volume

    /// Whether sound output is muted. nil when the output device has no
    /// mute, as with many displays.
    func isMuted() -> Bool? { Self.readMuted() }

    /// Same as isMuted, callable from any thread (the status poll runs on
    /// a queue of its own).
    nonisolated static func readMuted() -> Bool? {
        var error: NSDictionary?
        guard let result = NSAppleScript(source: "output muted of (get volume settings)")?
            .executeAndReturnError(&error), error == nil,
              result.descriptorType == typeTrue || result.descriptorType == typeFalse
                || result.descriptorType == typeBoolean else { return nil }
        return result.booleanValue
    }

    /// Flips mute. Returns nil when it could not be set this way.
    private func toggleMute() -> Bool? {
        guard let muted = isMuted() else { return nil }
        var error: NSDictionary?
        NSAppleScript(source: "set volume output muted \(muted ? "false" : "true")")?.executeAndReturnError(&error)
        guard error == nil, isMuted() == !muted else { return nil }
        return true
    }

    /// Off the main thread: a dial turn sends many changes, and running
    /// each script here held up key presses behind them.
    func setVolume(_ value: Double) {
        let percent = Int((min(1, max(0, value)) * 100).rounded())
        AppleScriptQueue.shared.async {
            NSAppleScript(source: "set volume output volume \(percent)")?.executeAndReturnError(nil)
        }
    }

    func currentVolume() -> Double? { Self.readVolume() }

    nonisolated static func readVolume() -> Double? {
        guard let result = NSAppleScript(source: "output volume of (get volume settings)")?
            .executeAndReturnError(nil) else { return nil }
        return Double(result.int32Value) / 100
    }

    /// ANSI layout virtual key codes.
    static let keyCodes: [String: Int] = [
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
        "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
        "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
        "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
        "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y,
        "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
        "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket,
        ";": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote, ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period,
        "/": kVK_ANSI_Slash, "\\": kVK_ANSI_Backslash, "`": kVK_ANSI_Grave,
        "return": kVK_Return, "tab": kVK_Tab, "space": kVK_Space, "delete": kVK_Delete,
        "escape": kVK_Escape, "left": kVK_LeftArrow, "right": kVK_RightArrow,
        "up": kVK_UpArrow, "down": kVK_DownArrow, "home": kVK_Home, "end": kVK_End,
        "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
        "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
    ]
}
