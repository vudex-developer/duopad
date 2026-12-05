import Foundation

/// The three display areas of the Desk screen. Pocket and Full have one
/// LCD, which shows a compact form of the sub display's widget.
public enum WidgetDisplay: String, Codable, CaseIterable, Sendable {
    case main, gauge, sub
}

public enum WidgetMode: String, Codable, CaseIterable, Sendable {
    case desk, pocket, full
}

public enum WidgetEntitlement: String, Codable, Sendable {
    case free, pro
}

/// Whoever knows what the user owns. The widget engine asks through this
/// and never looks at purchases itself.
public protocol WidgetEntitlementSource {
    func allows(_ requirement: WidgetEntitlement) -> Bool
}

/// Entitlements from the current plan, until the entitlement manager lands.
public struct PlanEntitlements: WidgetEntitlementSource {
    public let plan: PlanLimits
    public init(plan: PlanLimits) { self.plan = plan }
    public func allows(_ requirement: WidgetEntitlement) -> Bool {
        requirement == .free || plan.isPro
    }
}

public enum WidgetDataStatus: String, Codable, Sendable {
    /// Sample values. Never real information.
    case demo
    case loading
    case connected
    case disconnected
    /// The source stopped updating. The values are old.
    case stale
    case permissionRequired
    case error

    /// Whether the values may be shown as current, real information.
    public var isLive: Bool { self == .connected }
}

public struct WidgetField: Codable, Hashable, Sendable {
    public var label: String
    public var value: String
    public init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }
}

/// What every data provider hands to every renderer.
public struct WidgetData: Codable, Hashable, Sendable {
    /// Where the values come from, in words: "Mac", "This phone", "Sample data".
    public var source: String
    public var status: WidgetDataStatus
    public var updatedAt: Date
    public var title: String
    public var primaryValue: String
    public var secondaryValue: String
    public var unit: String
    /// 0...1, or nil when the widget has no bar or needle to drive.
    public var progress: Double?
    /// Extra rows, in display order.
    public var metadata: [WidgetField]

    public init(source: String, status: WidgetDataStatus, updatedAt: Date, title: String,
                primaryValue: String = "--", secondaryValue: String = "", unit: String = "",
                progress: Double? = nil, metadata: [WidgetField] = []) {
        self.source = source
        self.status = status
        self.updatedAt = updatedAt
        self.title = title
        self.primaryValue = primaryValue
        self.secondaryValue = secondaryValue
        self.unit = unit
        self.progress = progress.map { min(1, max(0, $0)) }
        self.metadata = metadata
    }

    /// Live data that has not been refreshed for `maxAge` seconds becomes
    /// stale, so it is not shown as current. `maxAge` of 0 means the source
    /// only speaks when something changes, and age says nothing.
    public func checked(at now: Date, maxAge: TimeInterval) -> WidgetData {
        guard status == .connected, maxAge > 0, now.timeIntervalSince(updatedAt) > maxAge else { return self }
        var copy = self
        copy.status = .stale
        return copy
    }

    /// The short label a renderer shows next to values that are not live.
    public var statusLabel: String? {
        switch status {
        case .connected: return nil
        case .demo: return "DEMO"
        case .loading: return "LOADING"
        case .disconnected: return "NO LINK"
        case .stale: return "STALE"
        case .permissionRequired: return "ALLOW ACCESS"
        case .error: return "ERROR"
        }
    }
}

public struct WidgetOption: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public init(_ id: String, _ name: String) {
        self.id = id
        self.name = name
    }
}

/// One entry of the widget registry.
public struct WidgetDescriptor: Hashable, Sendable, Identifiable {
    public var widgetId: String
    public var widgetName: String
    /// Up to six capitals, for the one-line displays.
    public var shortName: String
    public var category: String
    public var supportedDisplays: Set<WidgetDisplay>
    public var supportedModes: Set<WidgetMode>
    public var requiredEntitlement: WidgetEntitlement
    public var dataProviderId: String
    public var rendererId: String
    /// Seconds between refreshes. 0: the source speaks only on change.
    public var refreshInterval: TimeInterval
    public var configurableOptions: [WidgetOption]
    /// True while the provider has no real source and returns sample data.
    public var isSampleOnly: Bool

    public var id: String { widgetId }
}

public enum WidgetID {
    public static let daily = "w01.daily"
    public static let calendar = "w02.calendar"
    public static let system = "w03.system"
    public static let focus = "w04.focus"
    public static let render = "w05.render"
    public static let meeting = "w06.meeting"
    public static let notification = "w07.notification"
    public static let developer = "w08.developer"
    public static let worldClock = "w09.worldclock"
    public static let custom = "w10.custom"

    public static let mainClock = "main.clock"

    public static let gaugeVU = "gauge.vu"
    public static let gaugeCPU = "gauge.cpu"
    public static let gaugeGPU = "gauge.gpu"
    public static let gaugeBattery = "gauge.battery"
    public static let gaugeVolume = "gauge.volume"
    public static let gaugeNetwork = "gauge.network"
}

public enum WidgetRegistry {
    private static let everyMode: Set<WidgetMode> = [.desk, .pocket, .full]

    private static func sub(_ id: String, _ name: String, _ short: String, _ category: String,
                            _ entitlement: WidgetEntitlement, provider: String, renderer: String = "rows",
                            refresh: TimeInterval, main: Bool = false, sample: Bool,
                            options: [WidgetOption] = []) -> WidgetDescriptor {
        WidgetDescriptor(widgetId: id, widgetName: name, shortName: short, category: category,
                         supportedDisplays: main ? [.sub, .main] : [.sub], supportedModes: everyMode,
                         requiredEntitlement: entitlement, dataProviderId: provider, rendererId: renderer,
                         refreshInterval: refresh, configurableOptions: options, isSampleOnly: sample)
    }

    private static func gauge(_ id: String, _ name: String, _ short: String,
                              _ entitlement: WidgetEntitlement, provider: String,
                              refresh: TimeInterval, sample: Bool) -> WidgetDescriptor {
        // Only the Desk screen has a meter.
        WidgetDescriptor(widgetId: id, widgetName: name, shortName: short, category: "Gauge",
                         supportedDisplays: [.gauge], supportedModes: [.desk],
                         requiredEntitlement: entitlement, dataProviderId: provider, rendererId: "needle",
                         refreshInterval: refresh, configurableOptions: [], isSampleOnly: sample)
    }

    /// Whether widgets without a real data source are offered at all.
    ///
    /// Development builds keep them, labelled DEMO, so their layouts can be
    /// worked on. Release builds (TestFlight and the App Store) leave them
    /// out of every list, swipe and setting: the product only offers
    /// widgets that show real information. DuoPadKit is compiled in the
    /// app's configuration, so this follows the app's build.
    #if DEBUG
    public static let includesSamples = true
    #else
    public static let includesSamples = false
    #endif

    /// The widgets this build offers, in library order.
    public static let all: [WidgetDescriptor] = includesSamples ? library : library.filter { !$0.isSampleOnly }

    /// Every widget that exists, offered or not. A new widget is one more
    /// line here, a provider and, if the shared row renderer does not suit
    /// it, a renderer.
    public static let library: [WidgetDescriptor] = [
        sub(WidgetID.daily, "Daily Status", "DAILY", "Status", .free, provider: "daily", renderer: "daily",
            refresh: 0, sample: false),
        sub(WidgetID.calendar, "Calendar", "CAL", "Planning", .pro, provider: "calendar",
            refresh: 60, main: true, sample: true),
        sub(WidgetID.system, "System Monitor", "SYS", "Mac", .pro, provider: "system", refresh: 2, sample: true),
        sub(WidgetID.focus, "Focus Timer", "FOCUS", "Planning", .pro, provider: "focus", renderer: "focus",
            refresh: 1, main: true, sample: false,
            options: [WidgetOption("focusMinutes", "Focus length"), WidgetOption("breakMinutes", "Break length"),
                      WidgetOption("longBreakMinutes", "Long break length"),
                      WidgetOption("sessionsPerRound", "Sessions per round")]),
        sub(WidgetID.render, "Render Monitor", "RENDER", "Creator", .pro, provider: "render", refresh: 2, sample: true),
        sub(WidgetID.meeting, "Meeting Monitor", "MEET", "Mac", .pro, provider: "meeting", refresh: 1, sample: true),
        sub(WidgetID.notification, "Notifications", "NOTIF", "Mac", .pro, provider: "notification",
            refresh: 30, sample: true),
        sub(WidgetID.developer, "Developer Monitor", "DEV", "Creator", .pro, provider: "developer",
            refresh: 2, sample: true),
        sub(WidgetID.worldClock, "World Clock", "WORLD", "Planning", .pro, provider: "worldclock",
            renderer: "worldclock", refresh: 1, main: true, sample: false,
            options: [WidgetOption("cities", "Cities")]),
        sub(WidgetID.custom, "Custom Data", "CUSTOM", "Creator", .pro, provider: "custom", refresh: 5, sample: true),

        WidgetDescriptor(widgetId: WidgetID.mainClock, widgetName: "Clock", shortName: "CLOCK", category: "Status",
                         supportedDisplays: [.main], supportedModes: everyMode, requiredEntitlement: .free,
                         dataProviderId: "clock", rendererId: "clock", refreshInterval: 1,
                         configurableOptions: [], isSampleOnly: false),

        gauge(WidgetID.gaugeVU, "VU Meter", "VU", .free, provider: "gauge.vu", refresh: 0, sample: false),
        gauge(WidgetID.gaugeVolume, "Volume", "VOL", .pro, provider: "gauge.volume", refresh: 0, sample: false),
        gauge(WidgetID.gaugeBattery, "Phone Battery", "BATT", .pro, provider: "gauge.battery", refresh: 30, sample: false),
        gauge(WidgetID.gaugeCPU, "CPU", "CPU", .pro, provider: "gauge.cpu", refresh: 2, sample: true),
        gauge(WidgetID.gaugeGPU, "GPU", "GPU", .pro, provider: "gauge.gpu", refresh: 2, sample: true),
        gauge(WidgetID.gaugeNetwork, "Network", "NET", .pro, provider: "gauge.network", refresh: 2, sample: true),
    ]

    public static func widget(_ id: String) -> WidgetDescriptor? {
        all.first { $0.widgetId == id }
    }

    public static func widgets(for display: WidgetDisplay) -> [WidgetDescriptor] {
        all.filter { $0.supportedDisplays.contains(display) }
    }

    /// The free widget each display starts with.
    public static func defaultID(for display: WidgetDisplay) -> String {
        switch display {
        case .main: return WidgetID.mainClock
        case .gauge: return WidgetID.gaugeVU
        case .sub: return WidgetID.daily
        }
    }
}
