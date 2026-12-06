import Foundation

public enum DefaultDeck {
    private static func bind(_ id: String, _ title: String, _ symbol: String, _ tint: String, _ action: KeyAction,
                             _ emphasis: KeyEmphasis? = nil) -> KeyBinding {
        KeyBinding(key: PadKey(id: id, title: title, symbol: symbol, tint: tint, emphasis: emphasis), action: action)
    }

    public static let volumeDialID = "dial.volume"

    /// The built-in keys, most used first. They are free and do not count
    /// toward the free plan's limit on user-defined keys.
    public static let mac = BoundDeck(
        name: "Daily",
        pages: [
            // In the order of the plan's Desk layout (v0.4), so Pocket shows
            // its first 8, Desk its first 12 and Full its first 20. Planned
            // keys with no way to work on a Mac yet (Camera, Focus, Record,
            // Export) are left out; Spotlight and Timer take their places.
            BoundPage(id: "page.main", title: "Daily", bindings: [
                bind("k.mute", "Mute", "speaker.slash.fill", "#FF9F0A", .media(.mute), .accent),
                bind("k.spotlight", "Spotlight", "magnifyingglass", "#0A84FF", .shortcut(KeyChord("space", [.command]))),
                bind("k.screenshot", "Capture", "camera.viewfinder", "#30B0C7", .shortcut(KeyChord("4", [.command, .shift]))),
                bind("k.timer", "Timer", "timer", "#30D158", .timer(.toggle)),
                // Back and Ahead are the arrow keys, which step a video
                // 5 seconds in YouTube and most web players (the player
                // must be the front window). Prev and Next track come last.
                bind("k.back5", "Back", "gobackward.5", "#3A3A3C", .shortcut(KeyChord("left"))),
                bind("k.playpause", "Play", "playpause.fill", "#FF375F", .media(.playPause), .go),
                bind("k.ahead5", "Ahead", "goforward.5", "#3A3A3C", .shortcut(KeyChord("right"))),
                bind("k.music", "Music", "music.note", "#FF375F", .launchApp(bundleID: "com.apple.Music")),
                bind("k.copy", "Copy", "doc.on.doc", "#3A3A3C", .shortcut(KeyChord("c", [.command]))),
                bind("k.paste", "Paste", "doc.on.clipboard", "#3A3A3C", .shortcut(KeyChord("v", [.command]))),
                bind("k.appswitch", "Apps", "square.on.square", "#3A3A3C", .shortcut(KeyChord("tab", [.command]))),
                bind("k.lock", "Lock", "lock.fill", "#8E8E93", .shortcut(KeyChord("q", [.command, .control]))),
                bind("k.cut", "Cut", "scissors", "#3A3A3C", .shortcut(KeyChord("x", [.command]))),
                bind("k.undo", "Undo", "arrow.uturn.backward", "#3A3A3C", .shortcut(KeyChord("z", [.command]))),
                bind("k.redo", "Redo", "arrow.uturn.forward", "#3A3A3C", .shortcut(KeyChord("z", [.command, .shift]))),
                bind("k.save", "Save", "square.and.arrow.down", "#3A3A3C", .shortcut(KeyChord("s", [.command]))),
                bind("k.terminal", "Terminal", "terminal", "#3A3A3C", .launchApp(bundleID: "com.apple.Terminal")),
                bind("k.missioncontrol", "Mission", "rectangle.3.group", "#5E5CE6", .shortcut(KeyChord("up", [.control]))),
                bind("k.voldown", "Vol -", "speaker.minus.fill", "#3A3A3C", .media(.volumeDown)),
                bind("k.volup", "Vol +", "speaker.plus.fill", "#3A3A3C", .media(.volumeUp)),
                bind("k.safari", "Safari", "safari", "#0A84FF", .launchApp(bundleID: "com.apple.Safari")),
                bind("k.finder", "Finder", "folder.fill", "#64D2FF", .launchApp(bundleID: "com.apple.finder")),
                bind("k.notes", "Notes", "note.text", "#FFD60A", .launchApp(bundleID: "com.apple.Notes")),
                bind("k.find", "Find", "text.magnifyingglass", "#3A3A3C", .shortcut(KeyChord("f", [.command]))),
                bind("k.selectall", "Select All", "checklist", "#3A3A3C", .shortcut(KeyChord("a", [.command]))),
                bind("k.newtab", "New Tab", "plus.square.on.square", "#3A3A3C", .shortcut(KeyChord("t", [.command]))),
                bind("k.closewin", "Close", "xmark.square", "#3A3A3C", .shortcut(KeyChord("w", [.command]))),
                bind("k.prev", "Prev", "backward.fill", "#3A3A3C", .media(.previous)),
                bind("k.next", "Next", "forward.fill", "#3A3A3C", .media(.next)),
            ]),
            BoundPage(id: "page.meeting", title: "Meeting", bindings: [
                bind("m.zoommute", "Zoom Mute", "mic.slash.fill", "#FF453A", .shortcut(KeyChord("a", [.command, .shift])), .accent),
                bind("m.zoomvideo", "Zoom Video", "video.slash.fill", "#FF9F0A", .shortcut(KeyChord("v", [.command, .shift]))),
                bind("m.meetmute", "Meet Mute", "mic.slash", "#30D158", .shortcut(KeyChord("d", [.command]))),
                bind("m.meetcam", "Meet Cam", "video.slash", "#30D158", .shortcut(KeyChord("e", [.command]))),
                bind("m.timer", "Timer", "timer", "#30D158", .timer(.toggle)),
                bind("m.timerreset", "Timer Reset", "arrow.counterclockwise", "#8E8E93", .timer(.reset)),
            ]),
        ],
        dials: [PadDial(id: volumeDialID, title: "Volume", symbol: "speaker.wave.2.fill", value: 0.5)]
    )

    /// Tile contents for the demo mode that runs without a computer.
    public static let demoTiles = TileState(
        // A made-up app, so that no real product name shows in demo screens.
        frontApp: FrontAppTile(name: "Editor", bundleID: "app.duopad.demo.editor"),
        nowPlaying: NowPlayingTile(title: "Demo Track", artist: "VU:DECK", isPlaying: true),
        timer: TimerTile(elapsed: 0, isRunning: false)
    )
}
