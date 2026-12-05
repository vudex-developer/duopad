import Foundation

public enum DefaultDeck {
    private static func bind(_ id: String, _ title: String, _ symbol: String, _ tint: String, _ action: KeyAction,
                             _ emphasis: KeyEmphasis? = nil) -> KeyBinding {
        KeyBinding(key: PadKey(id: id, title: title, symbol: symbol, tint: tint, emphasis: emphasis), action: action)
    }

    public static let volumeDialID = "dial.volume"

    /// Ordered so the first six work as the free cover-screen set.
    public static let mac = BoundDeck(
        name: "기본",
        pages: [
            BoundPage(id: "page.main", title: "기본", bindings: [
                bind("k.playpause", "재생/정지", "playpause.fill", "#FF375F", .media(.playPause), .go),
                bind("k.mute", "음소거", "speaker.slash.fill", "#FF9F0A", .media(.mute), .accent),
                bind("k.missioncontrol", "미션 컨트롤", "rectangle.3.group", "#5E5CE6", .shortcut(KeyChord("up", [.control]))),
                bind("k.screenshot", "화면 캡처", "camera.viewfinder", "#30B0C7", .shortcut(KeyChord("4", [.command, .shift]))),
                bind("k.spotlight", "Spotlight", "magnifyingglass", "#0A84FF", .shortcut(KeyChord("space", [.command]))),
                bind("k.timer", "타이머", "timer", "#30D158", .timer(.toggle)),
                bind("k.prev", "이전 곡", "backward.fill", "#3A3A3C", .media(.previous)),
                bind("k.next", "다음 곡", "forward.fill", "#3A3A3C", .media(.next)),
                bind("k.copy", "복사", "doc.on.doc", "#3A3A3C", .shortcut(KeyChord("c", [.command]))),
                bind("k.paste", "붙여넣기", "doc.on.clipboard", "#3A3A3C", .shortcut(KeyChord("v", [.command]))),
                bind("k.undo", "실행 취소", "arrow.uturn.backward", "#3A3A3C", .shortcut(KeyChord("z", [.command]))),
                bind("k.redo", "다시 실행", "arrow.uturn.forward", "#3A3A3C", .shortcut(KeyChord("z", [.command, .shift]))),
                bind("k.appswitch", "앱 전환", "square.on.square", "#3A3A3C", .shortcut(KeyChord("tab", [.command]))),
                bind("k.closewin", "창 닫기", "xmark.square", "#3A3A3C", .shortcut(KeyChord("w", [.command]))),
                bind("k.lock", "화면 잠금", "lock.fill", "#8E8E93", .shortcut(KeyChord("q", [.command, .control]))),
                bind("k.safari", "Safari", "safari", "#0A84FF", .launchApp(bundleID: "com.apple.Safari")),
                bind("k.finder", "Finder", "folder.fill", "#64D2FF", .launchApp(bundleID: "com.apple.finder")),
                bind("k.notes", "메모", "note.text", "#FFD60A", .launchApp(bundleID: "com.apple.Notes")),
                bind("k.save", "저장", "square.and.arrow.down", "#3A3A3C", .shortcut(KeyChord("s", [.command]))),
                bind("k.find", "찾기", "text.magnifyingglass", "#3A3A3C", .shortcut(KeyChord("f", [.command]))),
                bind("k.selectall", "전체 선택", "checklist", "#3A3A3C", .shortcut(KeyChord("a", [.command]))),
                bind("k.newtab", "새 탭", "plus.square.on.square", "#3A3A3C", .shortcut(KeyChord("t", [.command]))),
                bind("k.voldown", "음량 내리기", "speaker.minus.fill", "#3A3A3C", .media(.volumeDown)),
                bind("k.volup", "음량 올리기", "speaker.plus.fill", "#3A3A3C", .media(.volumeUp)),
            ]),
            BoundPage(id: "page.meeting", title: "회의", bindings: [
                bind("m.zoommute", "Zoom 음소거", "mic.slash.fill", "#FF453A", .shortcut(KeyChord("a", [.command, .shift])), .accent),
                bind("m.zoomvideo", "Zoom 비디오", "video.slash.fill", "#FF9F0A", .shortcut(KeyChord("v", [.command, .shift]))),
                bind("m.meetmute", "Meet 음소거", "mic.slash", "#30D158", .shortcut(KeyChord("d", [.command]))),
                bind("m.meetcam", "Meet 카메라", "video.slash", "#30D158", .shortcut(KeyChord("e", [.command]))),
                bind("m.timer", "타이머", "timer", "#30D158", .timer(.toggle)),
                bind("m.timerreset", "타이머 초기화", "arrow.counterclockwise", "#8E8E93", .timer(.reset)),
            ]),
        ],
        dials: [PadDial(id: volumeDialID, title: "음량", symbol: "speaker.wave.2.fill", value: 0.5)]
    )

    /// Tile contents for the demo mode that runs without a computer.
    public static let demoTiles = TileState(
        frontApp: FrontAppTile(name: "Xcode", bundleID: "com.apple.dt.Xcode"),
        nowPlaying: NowPlayingTile(title: "데모 트랙", artist: "DuoPad", isPlaying: true),
        timer: TimerTile(elapsed: 0, isRunning: false)
    )
}
