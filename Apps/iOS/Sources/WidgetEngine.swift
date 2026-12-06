import SwiftUI
import UIKit
import DuoPadKit

/// The LCD widget engine on the phone: which widget each display shows,
/// the data it shows, and the user's widget settings.
///
/// The rules live in DuoPadKit (`WidgetRegistry`, `WidgetProviders`,
/// `WidgetSettings`), where they are tested. This class connects them to
/// the app's state and stores the settings.
@MainActor
final class WidgetEngine: ObservableObject {
    static let storageKey = "widgetSettings.v1"
    /// A widget on show together with whether it is only a Pro preview.
    struct Shown: Equatable {
        let widget: WidgetDescriptor
        let isPreview: Bool
    }

    private struct Preview: Equatable {
        let display: WidgetDisplay
        let widgetID: String
    }

    @Published var settings: WidgetSettings {
        didSet { if settings != oldValue { save() } }
    }
    /// A Pro widget a free user is trying out. It is never saved as their
    /// choice and goes away on its own.
    @Published private var preview: Preview?
    /// The Mac app that was in front when the user last picked a widget by
    /// hand. Automatic switching waits until another app comes forward.
    @Published private var heldForBundle: String?

    private let defaults: UserDefaults
    private var previewTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var stored = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(WidgetSettings.self, from: $0) } ?? WidgetSettings()
        // A launch starts on the default widget unless one is pinned.
        if stored.pinned == nil {
            stored.selected[WidgetDisplay.sub.rawValue] = stored.defaultWidget
        }
        settings = stored
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    // MARK: What is on show

    func entitlements(_ model: AppModel) -> WidgetEntitlementSource {
        PlanEntitlements(plan: model.plan)
    }

    func shown(_ display: WidgetDisplay, mode: WidgetMode, model: AppModel) -> Shown {
        if let preview, preview.display == display, let widget = WidgetRegistry.widget(preview.widgetID) {
            return Shown(widget: widget, isPreview: true)
        }
        let front = model.tiles.frontApp?.bundleID
        let widget = settings.effective(for: display, mode: mode, frontBundleID: front,
                                        manualHold: heldForBundle != nil && heldForBundle == front,
                                        entitlements: entitlements(model))
        return Shown(widget: widget, isPreview: false)
    }

    func context(_ model: AppModel, now: Date) -> WidgetContext {
        var c = WidgetContext()
        c.linked = model.isLinked
        c.demoMode = model.showsDemoLabels
        c.frontAppName = model.tiles.frontApp?.name
        c.frontAppBundleID = model.tiles.frontApp?.bundleID
        c.tilesUpdatedAt = model.tilesReceivedAt
        c.timerSeconds = model.timerSeconds(at: now)
        c.timerRunning = model.tiles.timer.isRunning
        c.volume = model.volumeDial?.value
        c.audioLevel = model.levelFeed.levels.level
        let battery = UIDevice.current.batteryLevel
        c.phoneBattery = battery >= 0 ? Double(battery) : nil
        c.phoneCharging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
        c.focus = settings.focus
        c.cities = settings.cities
        return c
    }

    func data(for shown: Shown, model: AppModel, now: Date) -> WidgetData {
        WidgetProviders.data(for: shown.widget, context: context(model, now: now), now: now)
    }

    /// The label next to values that are not live, or nil for live ones.
    func tag(for shown: Shown, data: WidgetData) -> String? {
        shown.isPreview ? "PRO PREVIEW" : data.statusLabel
    }

    // MARK: Choosing

    /// Makes `id` the display's widget. Returns false, and shows a preview
    /// instead, when the user's plan does not include it.
    @discardableResult
    func apply(_ id: String, on display: WidgetDisplay, model: AppModel) -> Bool {
        guard let widget = WidgetRegistry.widget(id), widget.supportedDisplays.contains(display) else { return false }
        guard entitlements(model).allows(widget.requiredEntitlement) else {
            showPreview(id, on: display)
            return false
        }
        clearPreview()
        settings.select(id, on: display)
        if display == .sub { heldForBundle = model.tiles.frontApp?.bundleID }
        return true
    }

    /// A swipe on a display: the next or the previous widget.
    func swipe(_ display: WidgetDisplay, by step: Int, mode: WidgetMode, model: AppModel) {
        let current = shown(display, mode: mode, model: model).widget.widgetId
        var next = current
        // Skip widgets that this screen cannot show.
        for _ in 0..<WidgetRegistry.all.count {
            next = settings.neighbour(of: next, on: display, by: step)
            if WidgetRegistry.widget(next)?.supportedModes.contains(mode) == true { break }
        }
        guard next != current else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        apply(next, on: display, model: model)
    }

    private func showPreview(_ id: String, on display: WidgetDisplay) {
        preview = Preview(display: display, widgetID: id)
        previewTask?.cancel()
        previewTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled else { return }
            self?.preview = nil
        }
    }

    func clearPreview() {
        previewTask?.cancel()
        preview = nil
    }

    // MARK: Focus timer

    private var clock: Double { Date().timeIntervalSinceReferenceDate }

    func toggleFocus() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        settings.focus.toggle(at: clock)
    }

    func resetFocus() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        settings.focus.reset()
    }

    func skipFocus() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        settings.focus.skip(at: clock)
    }

    // MARK: Style

    func look(for model: AppModel) -> LCDLook {
        let themeDefault = LCDStyles.defaultStyle(forTheme: WidgetTheme.activeID)
        let style = LCDStyles.resolve(chosen: settings.styleID, themeID: WidgetTheme.activeID,
                                      entitlements: entitlements(model))
        return LCDLook(style: style, paintsGlass: style.id != themeDefault.id)
    }
}

/// The theme on show, from the theme engine. Read on the main thread.
enum WidgetTheme {
    static var activeID: String { MainActor.assumeIsolated { ThemeStore.shared.activeThemeID } }
}

/// How LCD content is drawn right now.
///
/// The theme's own style is already in the screen artwork (the green glass
/// of the Retro plate), so nothing is painted for it. Any other style
/// paints its own glass over the artwork's.
struct LCDLook: Equatable {
    var style: LCDStyle
    var paintsGlass: Bool

    static var themeDefault: LCDLook {
        LCDLook(style: LCDStyles.defaultStyle(forTheme: WidgetTheme.activeID), paintsGlass: false)
    }

    var ink: Color { paintsGlass ? Color(hex: style.ink) : Retro.ink }
    var accent: Color { paintsGlass ? (style.accent.map { Color(hex: $0) } ?? ink) : ink }
    /// The words above the clock. A style brings its own only when it is
    /// chosen over the theme's.
    var headline: String { paintsGlass ? style.headline : "DESK CLOCK" }
    /// The colour of the glass, for text set in reverse.
    var paper: Color { Color(hex: style.background) }

    /// `size` is the size the bundled pixel font would be set at. The
    /// system faces run larger, so they are scaled to match.
    ///
    /// The theme's own style keeps the theme's LCD font, whatever face the
    /// style would use on another theme: the artwork was made with it.
    func font(_ size: CGFloat) -> Font {
        guard paintsGlass else { return Retro.lcdFont(size) }
        switch style.face {
        case .pixel: return Retro.lcdFont(size)
        case .mono: return .system(size: size * 0.66, weight: .semibold, design: .monospaced)
        case .rounded: return .system(size: size * 0.7, weight: .semibold, design: .rounded).monospacedDigit()
        case .serif: return .system(size: size * 0.7, weight: .semibold, design: .serif).monospacedDigit()
        }
    }
}

private struct LCDLookKey: EnvironmentKey {
    static let defaultValue = LCDLook.themeDefault
}

extension EnvironmentValues {
    var lcdLook: LCDLook {
        get { self[LCDLookKey.self] }
        set { self[LCDLookKey.self] = newValue }
    }
}
