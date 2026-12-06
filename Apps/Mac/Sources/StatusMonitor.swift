import AppKit
import DuoPadKit

/// Collects what the status tiles show: front app, current song, timer.
@MainActor
final class StatusMonitor {
    var onChange: ((TileState) -> Void)?

    private var frontApp: FrontAppTile?
    private var nowPlaying: NowPlayingTile?
    private var muted: Bool?
    private var volume: Double?
    /// Reads whether sound output is muted. Called off the main thread.
    var readMuted: (@Sendable () -> Bool?)?
    /// Reads the output volume, 0 to 1. Called off the main thread.
    var readVolume: (@Sendable () -> Double?)?
    private var watch = Stopwatch()
    private var pollTimer: Timer?
    private var observer: NSObjectProtocol?

    private var now: Double { Date().timeIntervalSinceReferenceDate }

    func snapshot() -> TileState {
        TileState(frontApp: frontApp, nowPlaying: nowPlaying, timer: watch.tile(at: now), muted: muted, volume: volume)
    }

    func start() {
        readFrontApp(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor in
                self?.readFrontApp(app)
                self?.publish()
            }
        }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollNowPlaying() }
        }
        pollNowPlaying()
    }

    /// A key just changed playback or sound. Read the new state now and
    /// once more shortly after, instead of waiting for the next poll: a
    /// player takes a moment to act on a media key.
    func refreshSoon() {
        pollNowPlaying()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            self?.pollNowPlaying()
        }
    }

    func timer(_ command: TimerCommand) {
        watch.apply(command, at: now)
        publish()
    }

    private func publish() {
        onChange?(snapshot())
    }

    private func readFrontApp(_ app: NSRunningApplication?) {
        guard let app, let name = app.localizedName else { return }
        frontApp = FrontAppTile(name: name, bundleID: app.bundleIdentifier ?? "")
    }

    // MARK: Now playing

    /// Asks Music and Spotify directly, and only when they are already
    /// running, so this never launches a player. The first query makes macOS
    /// ask the user for Automation permission.
    ///
    /// The scripts run on a queue of their own. On the main thread they
    /// held up key presses behind them (each query can take a while, up to
    /// its 2 second timeout), so keys from the phone arrived late.
    private func pollNowPlaying() {
        guard !polling else { pollAgain = true; return }
        polling = true
        let running = Self.players.filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.0).isEmpty
        }.map(\.1)
        let readMuted = self.readMuted, readVolume = self.readVolume
        AppleScriptQueue.shared.async {
            let found = Self.queryPlayers(running)
            let nowMuted = readMuted?()
            let nowVolume = readVolume?().map { ($0 * 100).rounded() / 100 }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.polling = false
                self.apply(found: found, muted: nowMuted, volume: nowVolume)
                if self.pollAgain {
                    self.pollAgain = false
                    self.pollNowPlaying()
                }
            }
        }
    }

    private var polling = false
    private var pollAgain = false
    private static let players = [("com.apple.Music", "Music"), ("com.spotify.client", "Spotify")]

    nonisolated private static func queryPlayers(_ names: [String]) -> NowPlayingTile? {
        var found: NowPlayingTile?
        for name in names {
            let source = """
            with timeout of 2 seconds
                tell application "\(name)"
                    if player state is stopped then return ""
                    return (name of current track) & "\\n" & (artist of current track) & "\\n" & ((player state is playing) as text)
                end tell
            end timeout
            """
            guard let text = NSAppleScript(source: source)?.executeAndReturnError(nil).stringValue,
                  !text.isEmpty else { continue }
            let parts = text.components(separatedBy: "\n")
            guard parts.count >= 3 else { continue }
            let tile = NowPlayingTile(title: parts[0], artist: parts[1], isPlaying: parts[2] == "true")
            if tile.isPlaying || found == nil { found = tile }
            if tile.isPlaying { break }
        }
        return found
    }

    private func apply(found: NowPlayingTile?, muted nowMuted: Bool?, volume nowVolume: Double?) {
        if found != nowPlaying || nowMuted != muted || nowVolume != volume {
            nowPlaying = found
            muted = nowMuted
            volume = nowVolume
            publish()
        }
    }
}
