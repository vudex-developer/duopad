import Foundation

public struct FrontAppTile: Codable, Hashable, Sendable {
    public var name: String
    public var bundleID: String
    public init(name: String, bundleID: String) {
        self.name = name
        self.bundleID = bundleID
    }
}

public struct NowPlayingTile: Codable, Hashable, Sendable {
    public var title: String
    public var artist: String
    public var isPlaying: Bool
    public init(title: String, artist: String, isPlaying: Bool) {
        self.title = title
        self.artist = artist
        self.isPlaying = isPlaying
    }
}

/// Elapsed seconds as of the moment the message was sent. The phone keeps
/// counting locally while `isRunning`, so the two clocks never need to agree.
public struct TimerTile: Codable, Hashable, Sendable {
    public var elapsed: Double
    public var isRunning: Bool
    public init(elapsed: Double, isRunning: Bool) {
        self.elapsed = elapsed
        self.isRunning = isRunning
    }
}

public struct TileState: Codable, Hashable, Sendable {
    public var frontApp: FrontAppTile?
    public var nowPlaying: NowPlayingTile?
    public var timer: TimerTile
    /// Whether the desktop's sound output is muted. nil when the desktop
    /// does not say, or the output device has no mute.
    public var muted: Bool?
    /// The desktop's output volume, 0 to 1, so the phone's dial follows a
    /// change made on the desktop. nil when the desktop does not say.
    public var volume: Double?

    public init(frontApp: FrontAppTile? = nil, nowPlaying: NowPlayingTile? = nil,
                timer: TimerTile = TimerTile(elapsed: 0, isRunning: false), muted: Bool? = nil,
                volume: Double? = nil) {
        self.volume = volume
        self.frontApp = frontApp
        self.nowPlaying = nowPlaying
        self.timer = timer
        self.muted = muted
    }
}

/// A stopwatch that survives pause and resume. Time is passed in so it can be tested.
public struct Stopwatch: Equatable, Sendable {
    public private(set) var accumulated: Double = 0
    public private(set) var startedAt: Double?

    public init() {}

    public var isRunning: Bool { startedAt != nil }

    public func elapsed(at now: Double) -> Double {
        accumulated + (startedAt.map { max(0, now - $0) } ?? 0)
    }

    public mutating func apply(_ command: TimerCommand, at now: Double) {
        switch command {
        case .toggle:
            if let start = startedAt {
                accumulated += max(0, now - start)
                startedAt = nil
            } else {
                startedAt = now
            }
        case .reset:
            accumulated = 0
            startedAt = nil
        }
    }

    public func tile(at now: Double) -> TimerTile {
        TimerTile(elapsed: elapsed(at: now), isRunning: isRunning)
    }
}

public enum ClockFormat {
    /// 75 -> "1:15", 3723 -> "1:02:03"
    public static func string(seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        return h > 0 ? "\(h):\(two(m)):\(two(s))" : "\(m):\(two(s))"
    }
}
