import Foundation

/// Everything the providers may read, as plain values. The app fills this
/// in from its own state, so providers stay free of UI and network code.
public struct WidgetContext: Sendable {
    /// A Mac is connected right now.
    public var linked = false
    /// The app is in its try-without-a-Mac mode. Nothing shown is real.
    public var demoMode = false
    public var frontAppName: String?
    public var frontAppBundleID: String?
    /// When the Mac last sent its status tiles.
    public var tilesUpdatedAt = Date.distantPast
    public var timerSeconds = 0.0
    public var timerRunning = false
    /// The Mac volume dial, 0...1.
    public var volume: Double?
    /// The Mac's audio output level, 0...1.
    public var audioLevel = 0.0
    /// This phone's battery, 0...1. nil when the system does not report it.
    public var phoneBattery: Double?
    public var phoneCharging = false
    public var focus = FocusTimer()
    public var cities = WorldClock.defaultCities
    public var localTimeZone = TimeZone.current

    public init() {}
}

public enum WidgetProviders {
    public static let sampleSource = "Sample data"
    public static let macSource = "Mac"
    public static let phoneSource = "This phone"

    /// The data for one registry entry, already checked for staleness.
    public static func data(for widget: WidgetDescriptor, context: WidgetContext, now: Date) -> WidgetData {
        let raw = data(provider: widget.dataProviderId, context: context, now: now)
        return raw.checked(at: now, maxAge: widget.refreshInterval * 3)
    }

    public static func data(provider: String, context c: WidgetContext, now: Date) -> WidgetData {
        switch provider {
        case "daily": return daily(c, now)
        case "clock": return clock(c, now)
        case "focus": return focus(c, now)
        case "worldclock": return worldClock(c, now)
        case "calendar": return calendar(now)
        case "system": return system(now)
        case "render": return render(now)
        case "meeting": return meeting(now)
        case "notification": return notification(now)
        case "developer": return developer(now)
        case "custom": return custom(now)
        case "gauge.vu": return vu(c, now)
        case "gauge.volume": return volume(c, now)
        case "gauge.battery": return battery(c, now)
        case "gauge.cpu": return sampleGauge("CPU", wave(now, 0.42, 0.18, 7), now)
        case "gauge.gpu": return sampleGauge("GPU", wave(now, 0.55, 0.25, 11), now)
        case "gauge.network": return sampleGauge("NET", wave(now, 0.3, 0.22, 5), now)
        default:
            // An unknown provider is an error on that one display only.
            return WidgetData(source: provider, status: .error, updatedAt: now, title: "NO DATA SOURCE")
        }
    }

    // MARK: Real sources

    /// Mac values are real only while a Mac is connected. In demo mode they
    /// are the demo's own, and say so. With no link nothing old is kept.
    private static func macStatus(_ c: WidgetContext) -> WidgetDataStatus {
        c.demoMode ? .demo : (c.linked ? .connected : .disconnected)
    }

    /// The main clock. The time is the phone's own; beside it the clock
    /// lists what the app already knows, so the largest LCD is not just a
    /// time: the Mac link, its front app, the Mac timer and, while it runs,
    /// the focus timer. Each line says plainly when the Mac is not there.
    private static func clock(_ c: WidgetContext, _ now: Date) -> WidgetData {
        let status = macStatus(c)
        var fields = [
            WidgetField("MAC", status == .connected ? "LINKED" : (c.demoMode ? "DEMO" : "NO LINK")),
            WidgetField("APP", status == .disconnected ? "--" : lcdAppName(c)),
            WidgetField("TIMER", ClockFormat.string(seconds: c.timerSeconds)),
        ]
        let focus = c.focus.snapshot(at: now.timeIntervalSinceReferenceDate)
        if focus.isRunning {
            fields.append(WidgetField(focus.phase.label, ClockFormat.string(seconds: focus.remaining.rounded(.up))))
        }
        return WidgetData(source: phoneSource, status: .connected, updatedAt: now, title: "DESK CLOCK",
                          metadata: fields)
    }

    /// The Mac's front app as the LCD shows it. The LCD font has Latin
    /// letters only, and a Mac in another language names many apps in it
    /// (사진 for Photos), so such a name is replaced by the last part of
    /// the app's bundle ID: com.apple.Photos reads PHOTOS.
    static func lcdAppName(_ c: WidgetContext) -> String {
        guard let name = c.frontAppName, !name.isEmpty else { return "--" }
        if name.unicodeScalars.allSatisfy({ $0.isASCII }) { return name.uppercased() }
        if let last = c.frontAppBundleID?.split(separator: ".").last,
           last.unicodeScalars.allSatisfy({ $0.isASCII }) {
            return String(last).uppercased()
        }
        return name.uppercased()
    }

    private static func daily(_ c: WidgetContext, _ now: Date) -> WidgetData {
        let status = macStatus(c)
        let shown = status != .disconnected
        return WidgetData(
            source: c.demoMode ? sampleSource : macSource, status: status,
            updatedAt: c.linked ? c.tilesUpdatedAt : now, title: "FRONT APP",
            primaryValue: shown ? lcdAppName(c) : "--",
            secondaryValue: ClockFormat.string(seconds: c.timerSeconds),
            metadata: [WidgetField("LINK", status == .connected ? "MAC LINKED" : (c.demoMode ? "DEMO" : "NO LINK")),
                       WidgetField("TIMER", c.timerRunning ? "RUNNING" : "STOPPED")])
    }

    private static func focus(_ c: WidgetContext, _ now: Date) -> WidgetData {
        let s = c.focus.snapshot(at: now.timeIntervalSinceReferenceDate)
        return WidgetData(
            source: phoneSource, status: .connected, updatedAt: now, title: s.phase.label,
            primaryValue: ClockFormat.string(seconds: s.remaining.rounded(.up)),
            secondaryValue: "SESSION \(min(s.sessionInRound + (s.phase == .focus ? 1 : 0), s.sessionsPerRound))/\(s.sessionsPerRound)",
            progress: s.progress,
            metadata: [WidgetField("STATE", s.isRunning ? "RUNNING" : "PAUSED"),
                       WidgetField("DONE", "\(s.completedTotal)")])
    }

    private static func worldClock(_ c: WidgetContext, _ now: Date) -> WidgetData {
        let readings = c.cities.compactMap { WorldClock.reading($0, at: now, local: c.localTimeZone) }
        guard let first = readings.first else {
            return WidgetData(source: phoneSource, status: .error, updatedAt: now, title: "WORLD CLOCK",
                              secondaryValue: "NO CITY SET")
        }
        return WidgetData(
            source: phoneSource, status: .connected, updatedAt: now, title: first.city,
            primaryValue: first.time, secondaryValue: "\(first.date)  \(first.offset)",
            metadata: readings.dropFirst().map { WidgetField($0.city, "\($0.time) \($0.offset)") })
    }

    private static func vu(_ c: WidgetContext, _ now: Date) -> WidgetData {
        let status = macStatus(c)
        return WidgetData(source: c.demoMode ? sampleSource : macSource, status: status, updatedAt: now, title: "VU",
                          progress: status == .disconnected ? 0 : c.audioLevel)
    }

    private static func volume(_ c: WidgetContext, _ now: Date) -> WidgetData {
        let status = macStatus(c)
        guard status != .disconnected, let volume = c.volume else {
            return WidgetData(source: macSource, status: .disconnected, updatedAt: now, title: "VOL", progress: 0)
        }
        return WidgetData(source: c.demoMode ? sampleSource : macSource, status: status, updatedAt: now, title: "VOL",
                          primaryValue: "\(Int((volume * 100).rounded()))", unit: "%", progress: volume)
    }

    private static func battery(_ c: WidgetContext, _ now: Date) -> WidgetData {
        guard let level = c.phoneBattery else {
            return WidgetData(source: phoneSource, status: .error, updatedAt: now, title: "BATT", progress: 0)
        }
        return WidgetData(source: phoneSource, status: .connected, updatedAt: now, title: "BATT",
                          primaryValue: "\(Int((level * 100).rounded()))", secondaryValue: c.phoneCharging ? "CHARGING" : "",
                          unit: "%", progress: level)
    }

    // MARK: Sample sources
    //
    // These widgets have no real source yet. Everything they return has
    // status `.demo`, and renderers label that. When a real source arrives,
    // replace the function and clear `isSampleOnly` in the registry.

    /// A slow, repeatable wobble so sample gauges and bars are not frozen.
    private static func wave(_ now: Date, _ base: Double, _ swing: Double, _ period: Double) -> Double {
        min(1, max(0, base + swing * sin(now.timeIntervalSinceReferenceDate / period)))
    }

    private static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))" }

    private static func sample(_ now: Date, _ title: String, _ primary: String, _ secondary: String = "",
                               unit: String = "", progress: Double? = nil, _ rows: [WidgetField] = []) -> WidgetData {
        WidgetData(source: sampleSource, status: .demo, updatedAt: now, title: title, primaryValue: primary,
                   secondaryValue: secondary, unit: unit, progress: progress, metadata: rows)
    }

    private static func sampleGauge(_ title: String, _ value: Double, _ now: Date) -> WidgetData {
        sample(now, title, percent(value), unit: "%", progress: value)
    }

    private static func clockText(_ date: Date) -> String {
        WorldClock.reading(WorldCity("", TimeZone.current.identifier), at: date)?.time ?? "--:--"
    }

    private static func calendar(_ now: Date) -> WidgetData {
        // The sample event is always at the next half hour.
        let t = now.timeIntervalSinceReferenceDate
        let start = (t / 1800).rounded(.up) * 1800
        let minutes = max(1, Int(((start - t) / 60).rounded(.up)))
        return sample(now, "NEXT EVENT", clockText(Date(timeIntervalSinceReferenceDate: start)), "TEAM MEETING",
                      [WidgetField("STARTS IN", "\(minutes) MIN"), WidgetField("THEN", "LUNCH")])
    }

    private static func system(_ now: Date) -> WidgetData {
        let cpu = wave(now, 0.32, 0.2, 7)
        return sample(now, "MAC SYSTEM", percent(cpu), unit: "%", progress: cpu,
                      [WidgetField("CPU", percent(cpu) + "%"), WidgetField("RAM", "62%"),
                       WidgetField("SSD", "48%"), WidgetField("BATTERY", "84%")])
    }

    private static func render(_ now: Date) -> WidgetData {
        let total = 240
        let frame = Int(now.timeIntervalSinceReferenceDate / 2) % total + 1
        let left = (total - frame) * 2
        return sample(now, "RENDERING", percent(Double(frame) / Double(total)), "SHOT_042", unit: "%",
                      progress: Double(frame) / Double(total),
                      [WidgetField("FRAME", "\(frame)/\(total)"),
                       WidgetField("REMAINING", ClockFormat.string(seconds: Double(left)))])
    }

    private static func meeting(_ now: Date) -> WidgetData {
        let elapsed = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
        return sample(now, "MEETING", ClockFormat.string(seconds: elapsed), "ZOOM",
                      [WidgetField("MICROPHONE", "MUTED"), WidgetField("CAMERA", "ON")])
    }

    private static func notification(_ now: Date) -> WidgetData {
        sample(now, "INBOX", "08", "UNREAD",
               [WidgetField("MAIL", "03"), WidgetField("SLACK", "04"), WidgetField("MESSAGE", "01"),
                WidgetField("LAST UPDATE", clockText(now))])
    }

    private static func developer(_ now: Date) -> WidgetData {
        let build = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 40) / 40
        return sample(now, "BUILD", percent(build), "MYAPP", unit: "%", progress: build,
                      [WidgetField("TESTS", "31/31"), WidgetField("DEPLOY", "IDLE")])
    }

    private static func custom(_ now: Date) -> WidgetData {
        let value = wave(now, 0.5, 0.3, 13)
        return sample(now, "CUSTOM DATA", percent(value), "NO SOURCE SET", unit: "%", progress: value)
    }
}
