import Foundation

/// Shows a widget while a given Mac app is in front.
public struct AutoSwitchRule: Codable, Hashable, Sendable, Identifiable {
    public var appName: String
    public var bundleID: String
    public var widgetID: String
    public var id: String { bundleID }
    public init(appName: String, bundleID: String, widgetID: String) {
        self.appName = appName
        self.bundleID = bundleID
        self.widgetID = widgetID
    }
}

/// Everything the user chose about the LCDs. One value, stored as JSON.
/// It does not depend on the theme or the screen mode, so changing either
/// keeps it.
public struct WidgetSettings: Codable, Equatable, Sendable {
    /// Display name to widget id.
    public var selected: [String: String]
    /// The user's order for the sub display's widgets. Ids not listed
    /// follow in library order.
    public var order: [String]
    /// A sub display widget that automatic switching must not replace.
    public var pinned: String?
    /// The sub display widget shown at launch and when no automatic rule applies.
    public var defaultWidget: String
    public var autoSwitch: Bool
    public var rules: [AutoSwitchRule]
    /// nil: the theme's own LCD style.
    public var styleID: String?
    public var cities: [WorldCity]
    public var focus: FocusTimer

    /// The starting rules, limited to widgets this build offers.
    public static var defaultRules: [AutoSwitchRule] {
        suggestedRules.filter { WidgetRegistry.widget($0.widgetID) != nil }
    }

    /// Rules worth suggesting once their widgets have real data.
    public static let suggestedRules = [
        AutoSwitchRule(appName: "Xcode", bundleID: "com.apple.dt.Xcode", widgetID: WidgetID.developer),
        AutoSwitchRule(appName: "Blender", bundleID: "org.blenderfoundation.blender", widgetID: WidgetID.render),
        AutoSwitchRule(appName: "Zoom", bundleID: "us.zoom.xos", widgetID: WidgetID.meeting),
    ]

    public init() {
        selected = [:]
        order = []
        pinned = nil
        defaultWidget = WidgetID.daily
        autoSwitch = false
        rules = Self.defaultRules
        styleID = nil
        cities = WorldClock.defaultCities
        focus = FocusTimer()
    }

    private enum CodingKeys: String, CodingKey {
        case selected, order, pinned, defaultWidget, autoSwitch, rules, styleID, cities, focus
    }

    /// Reads what is there and keeps the defaults for the rest, so settings
    /// saved by an older build still load.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        selected = try c.decodeIfPresent([String: String].self, forKey: .selected) ?? selected
        order = try c.decodeIfPresent([String].self, forKey: .order) ?? order
        pinned = try c.decodeIfPresent(String.self, forKey: .pinned)
        defaultWidget = try c.decodeIfPresent(String.self, forKey: .defaultWidget) ?? defaultWidget
        autoSwitch = try c.decodeIfPresent(Bool.self, forKey: .autoSwitch) ?? autoSwitch
        rules = try c.decodeIfPresent([AutoSwitchRule].self, forKey: .rules) ?? rules
        styleID = try c.decodeIfPresent(String.self, forKey: .styleID)
        cities = try c.decodeIfPresent([WorldCity].self, forKey: .cities) ?? cities
        focus = try c.decodeIfPresent(FocusTimer.self, forKey: .focus) ?? focus
    }

    // MARK: Lists

    /// The display's widgets in the user's order.
    public func widgets(for display: WidgetDisplay) -> [WidgetDescriptor] {
        let library = WidgetRegistry.widgets(for: display)
        guard display == .sub else { return library }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return library.enumerated().sorted { a, b in
            let ra = rank[a.element.widgetId], rb = rank[b.element.widgetId]
            if let ra, let rb { return ra < rb }
            if ra != nil || rb != nil { return ra != nil }
            return a.offset < b.offset
        }.map(\.element)
    }

    public mutating func move(widget id: String, toIndex index: Int) {
        var ids = widgets(for: .sub).map(\.widgetId)
        guard let from = ids.firstIndex(of: id) else { return }
        ids.remove(at: from)
        ids.insert(id, at: min(max(0, index), ids.count))
        order = ids
    }

    // MARK: Selection

    private func valid(_ id: String?, on display: WidgetDisplay) -> String? {
        guard let id, let widget = WidgetRegistry.widget(id), widget.supportedDisplays.contains(display) else { return nil }
        return id
    }

    /// What the user picked for a display, whether or not they may use it.
    public func selection(for display: WidgetDisplay) -> String {
        valid(selected[display.rawValue], on: display)
            ?? (display == .sub ? valid(defaultWidget, on: .sub) : nil)
            ?? WidgetRegistry.defaultID(for: display)
    }

    /// Picking a widget by hand. A pin follows the hand.
    public mutating func select(_ id: String, on display: WidgetDisplay) {
        guard valid(id, on: display) != nil else { return }
        selected[display.rawValue] = id
        if display == .sub, pinned != nil { pinned = id }
    }

    /// The neighbour of `id` in the display's list, wrapping round.
    public func neighbour(of id: String, on display: WidgetDisplay, by step: Int) -> String {
        let ids = widgets(for: display).map(\.widgetId)
        guard !ids.isEmpty else { return id }
        let index = ids.firstIndex(of: id) ?? 0
        return ids[((index + step) % ids.count + ids.count) % ids.count]
    }

    /// The widget a display shows.
    ///
    /// - A widget the user is not entitled to is never shown as theirs: the
    ///   display falls back to its free widget.
    /// - On the sub display a pin wins. Otherwise, with automatic switching
    ///   on, the rule for the Mac's front app wins unless the user has just
    ///   picked something by hand for this app (`manualHold`).
    public func effective(for display: WidgetDisplay, mode: WidgetMode = .desk, frontBundleID: String? = nil,
                          manualHold: Bool = false, entitlements: WidgetEntitlementSource) -> WidgetDescriptor {
        let fallback = WidgetRegistry.widget(WidgetRegistry.defaultID(for: display)) ?? WidgetRegistry.all[0]
        func usable(_ id: String?) -> WidgetDescriptor? {
            guard let id = valid(id, on: display), let widget = WidgetRegistry.widget(id),
                  widget.supportedModes.contains(mode), entitlements.allows(widget.requiredEntitlement) else { return nil }
            return widget
        }
        guard display == .sub else { return usable(selection(for: display)) ?? fallback }
        if let pinned = usable(pinned) { return pinned }
        if autoSwitch, entitlements.allows(.pro) {
            if !manualHold, let bundle = frontBundleID,
               let rule = activeRules.first(where: { $0.bundleID.caseInsensitiveCompare(bundle) == .orderedSame }),
               let widget = usable(rule.widgetID) {
                return widget
            }
            if !manualHold { return usable(defaultWidget) ?? fallback }
        }
        return usable(selection(for: .sub)) ?? fallback
    }

    // MARK: Rules and cities

    /// The rules whose widget this build offers. Stored rules for other
    /// widgets are kept, in case a later build offers them, but not shown.
    public var activeRules: [AutoSwitchRule] {
        rules.filter { WidgetRegistry.widget($0.widgetID) != nil }
    }

    public mutating func setRule(appName: String, bundleID: String, widgetID: String) {
        if let index = rules.firstIndex(where: { $0.bundleID == bundleID }) {
            rules[index].widgetID = widgetID
        } else {
            rules.append(AutoSwitchRule(appName: appName, bundleID: bundleID, widgetID: widgetID))
        }
    }

    /// Adds or removes a city. At most `WorldClock.maxCities`, at least one.
    public mutating func toggle(city: WorldCity) {
        if let index = cities.firstIndex(of: city) {
            if cities.count > 1 { cities.remove(at: index) }
        } else if cities.count < WorldClock.maxCities {
            cities.append(city)
        }
    }
}
