import Foundation

/// A pomodoro timer: focus, short break, and a long break after each round.
///
/// It stores when the current phase ends, not a ticking count, so it keeps
/// correct time across a relaunch. Time is passed in so it can be tested.
public struct FocusTimer: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable {
        case focus, shortBreak, longBreak

        public var label: String {
            switch self {
            case .focus: return "FOCUS"
            case .shortBreak: return "BREAK"
            case .longBreak: return "LONG BREAK"
            }
        }
    }

    public struct Snapshot: Equatable, Sendable {
        public var phase: Phase
        public var remaining: Double
        /// How much of the phase has passed, 0...1.
        public var progress: Double
        public var isRunning: Bool
        /// Focus sessions finished in this round.
        public var sessionInRound: Int
        public var sessionsPerRound: Int
        public var completedTotal: Int
    }

    public var focusMinutes: Int
    public var breakMinutes: Int
    public var longBreakMinutes: Int
    public var sessionsPerRound: Int

    public private(set) var phase: Phase = .focus
    /// Focus sessions finished since the last reset.
    public private(set) var completedSessions = 0
    /// Seconds left in the phase while paused. nil: the phase has not started.
    public private(set) var remainingWhenPaused: Double?
    /// Reference-date seconds at which the running phase ends. nil: not running.
    public private(set) var endsAt: Double?

    public init(focusMinutes: Int = 25, breakMinutes: Int = 5, longBreakMinutes: Int = 15, sessionsPerRound: Int = 4) {
        self.focusMinutes = focusMinutes
        self.breakMinutes = breakMinutes
        self.longBreakMinutes = longBreakMinutes
        self.sessionsPerRound = sessionsPerRound
    }

    public var isRunning: Bool { endsAt != nil }

    public func duration(of phase: Phase) -> Double {
        switch phase {
        case .focus: return Double(max(1, focusMinutes)) * 60
        case .shortBreak: return Double(max(1, breakMinutes)) * 60
        case .longBreak: return Double(max(1, longBreakMinutes)) * 60
        }
    }

    private var round: Int { max(1, sessionsPerRound) }

    private mutating func finishPhase() {
        if phase == .focus {
            completedSessions += 1
            phase = completedSessions % round == 0 ? .longBreak : .shortBreak
        } else {
            phase = .focus
        }
    }

    /// Moves through every phase that ended before `now`. A timer left
    /// running for more than a round's worth of phases stops at a fresh
    /// focus phase instead of counting sessions nobody sat through.
    public mutating func advance(to now: Double) {
        var steps = 0
        while let end = endsAt, now >= end {
            finishPhase()
            steps += 1
            if steps > round * 2 {
                phase = .focus
                endsAt = nil
                remainingWhenPaused = nil
                return
            }
            endsAt = end + duration(of: phase)
        }
    }

    public mutating func toggle(at now: Double) {
        advance(to: now)
        if let end = endsAt {
            remainingWhenPaused = max(0, end - now)
            endsAt = nil
        } else {
            endsAt = now + (remainingWhenPaused ?? duration(of: phase))
            remainingWhenPaused = nil
        }
    }

    /// Ends the current phase now and waits at the start of the next one.
    public mutating func skip(at now: Double) {
        advance(to: now)
        let wasRunning = isRunning
        finishPhase()
        remainingWhenPaused = nil
        endsAt = wasRunning ? now + duration(of: phase) : nil
    }

    public mutating func reset() {
        phase = .focus
        completedSessions = 0
        remainingWhenPaused = nil
        endsAt = nil
    }

    public func snapshot(at now: Double) -> Snapshot {
        var copy = self
        copy.advance(to: now)
        let total = copy.duration(of: copy.phase)
        let remaining = copy.endsAt.map { max(0, $0 - now) } ?? copy.remainingWhenPaused ?? total
        let inRound = copy.completedSessions % copy.round
        return Snapshot(phase: copy.phase, remaining: min(remaining, total),
                        progress: min(1, max(0, 1 - remaining / total)), isRunning: copy.isRunning,
                        // During the long break the round just finished is shown full.
                        sessionInRound: copy.phase == .longBreak ? copy.round : inRound,
                        sessionsPerRound: copy.round, completedTotal: copy.completedSessions)
    }
}

public struct WorldCity: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var timeZoneID: String
    public var id: String { timeZoneID }
    public init(_ name: String, _ timeZoneID: String) {
        self.name = name
        self.timeZoneID = timeZoneID
    }
}

public enum WorldClock {
    public static let cities: [WorldCity] = [
        WorldCity("Seoul", "Asia/Seoul"), WorldCity("Tokyo", "Asia/Tokyo"),
        WorldCity("Shanghai", "Asia/Shanghai"), WorldCity("Singapore", "Asia/Singapore"),
        WorldCity("Mumbai", "Asia/Kolkata"), WorldCity("Dubai", "Asia/Dubai"),
        WorldCity("Berlin", "Europe/Berlin"), WorldCity("Paris", "Europe/Paris"),
        WorldCity("London", "Europe/London"), WorldCity("Sao Paulo", "America/Sao_Paulo"),
        WorldCity("New York", "America/New_York"), WorldCity("Chicago", "America/Chicago"),
        WorldCity("Denver", "America/Denver"), WorldCity("Los Angeles", "America/Los_Angeles"),
        WorldCity("Honolulu", "Pacific/Honolulu"), WorldCity("Sydney", "Australia/Sydney"),
        WorldCity("Auckland", "Pacific/Auckland"),
    ]

    public static let defaultCities = [WorldCity("New York", "America/New_York"),
                                       WorldCity("London", "Europe/London"),
                                       WorldCity("Tokyo", "Asia/Tokyo")]
    public static let maxCities = 3

    public struct Reading: Equatable, Sendable {
        public var city: String
        /// "09:41", 24-hour.
        public var time: String
        /// "SAT 05 DEC"
        public var date: String
        /// "+9H", "-3:30H" or "SAME", against the phone's own time zone.
        public var offset: String
    }

    private static let days = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
    private static let months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]

    private static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    /// nil if the system does not know the city's time zone.
    public static func reading(_ city: WorldCity, at now: Date, local: TimeZone = .current) -> Reading? {
        guard let zone = TimeZone(identifier: city.timeZoneID) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.hour, .minute, .day, .month, .weekday], from: now)
        guard let hour = c.hour, let minute = c.minute, let day = c.day,
              let month = c.month, let weekday = c.weekday else { return nil }
        let minutes = (zone.secondsFromGMT(for: now) - local.secondsFromGMT(for: now)) / 60
        let offset: String
        if minutes == 0 {
            offset = "SAME"
        } else {
            let h = abs(minutes) / 60, m = abs(minutes) % 60
            offset = (minutes > 0 ? "+" : "-") + (m == 0 ? "\(h)H" : "\(h):\(two(m))H")
        }
        return Reading(city: city.name.uppercased(), time: "\(two(hour)):\(two(minute))",
                       date: "\(days[(weekday - 1) % 7]) \(two(day)) \(months[(month - 1) % 12])", offset: offset)
    }
}
