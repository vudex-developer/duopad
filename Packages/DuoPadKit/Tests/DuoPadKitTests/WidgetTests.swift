import XCTest
@testable import DuoPadKit

final class WidgetTests: XCTestCase {
    private let free = PlanEntitlements(plan: PlanLimits(isPro: false))
    private let pro = PlanEntitlements(plan: PlanLimits(isPro: true))
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    // MARK: Registry

    func testLibraryHasTenSubWidgetsAndOnlyDailyIsFree() {
        let subs = WidgetRegistry.library.filter { $0.supportedDisplays.contains(.sub) }
        XCTAssertEqual(subs.count, 10)
        XCTAssertEqual(subs.filter { $0.requiredEntitlement == .free }.map(\.widgetId), [WidgetID.daily])
        XCTAssertEqual(Set(WidgetRegistry.library.map(\.widgetId)).count, WidgetRegistry.library.count)
    }

    /// The widgets with real data. Release builds offer these and nothing else.
    private let realWidgets: Set<String> = [
        WidgetID.daily, WidgetID.focus, WidgetID.worldClock, WidgetID.mainClock,
        WidgetID.gaugeVU, WidgetID.gaugeVolume, WidgetID.gaugeBattery,
    ]

    func testReleaseBuildsOfferOnlyWidgetsWithRealData() {
        XCTAssertEqual(Set(WidgetRegistry.library.filter { !$0.isSampleOnly }.map(\.widgetId)), realWidgets)
        let offered = Set(WidgetRegistry.all.map(\.widgetId))
        if WidgetRegistry.includesSamples {
            XCTAssertEqual(offered.count, WidgetRegistry.library.count)
        } else {
            XCTAssertEqual(offered, realWidgets)
            XCTAssertNil(WidgetRegistry.widget(WidgetID.calendar))
            XCTAssertEqual(WidgetRegistry.widgets(for: .sub).map(\.widgetId),
                           [WidgetID.daily, WidgetID.focus, WidgetID.worldClock])
            XCTAssertEqual(WidgetRegistry.widgets(for: .gauge).map(\.widgetId),
                           [WidgetID.gaugeVU, WidgetID.gaugeVolume, WidgetID.gaugeBattery])
            XCTAssertTrue(WidgetSettings.defaultRules.isEmpty)
            // A choice stored by a development build falls back to a real widget.
            var settings = WidgetSettings()
            settings.selected[WidgetDisplay.sub.rawValue] = WidgetID.system
            settings.pinned = WidgetID.calendar
            settings.autoSwitch = true
            settings.rules = WidgetSettings.suggestedRules
            XCTAssertEqual(settings.effective(for: .sub, frontBundleID: "com.apple.dt.Xcode",
                                              entitlements: pro).widgetId, WidgetID.daily)
            XCTAssertTrue(settings.activeRules.isEmpty)
        }
    }

    func testEveryDisplayHasAFreeDefaultAndEveryProviderAnswers() {
        for display in WidgetDisplay.allCases {
            let widget = WidgetRegistry.widget(WidgetRegistry.defaultID(for: display))
            XCTAssertEqual(widget?.requiredEntitlement, .free)
            XCTAssertEqual(widget?.supportedDisplays.contains(display), true)
        }
        var context = WidgetContext()
        context.linked = true
        context.phoneBattery = 0.5
        context.volume = 0.5
        for widget in WidgetRegistry.library {
            let data = WidgetProviders.data(for: widget, context: context, now: now)
            XCTAssertNotEqual(data.status, .error, widget.widgetId)
        }
    }

    // MARK: Data honesty

    func testSampleOnlyWidgetsAlwaysSayDemo() {
        var context = WidgetContext()
        context.linked = true
        for widget in WidgetRegistry.library where widget.isSampleOnly {
            let data = WidgetProviders.data(for: widget, context: context, now: now)
            XCTAssertEqual(data.status, .demo, widget.widgetId)
            XCTAssertEqual(data.statusLabel, "DEMO")
            XCTAssertEqual(data.source, WidgetProviders.sampleSource)
        }
    }

    func testDailyStatusFollowsTheLink() throws {
        let daily = try XCTUnwrap(WidgetRegistry.widget(WidgetID.daily))
        var context = WidgetContext()
        context.frontAppName = "Xcode"
        XCTAssertEqual(WidgetProviders.data(for: daily, context: context, now: now).status, .disconnected)
        // The app name from before the link dropped is not shown.
        XCTAssertEqual(WidgetProviders.data(for: daily, context: context, now: now).primaryValue, "--")
        context.linked = true
        let linked = WidgetProviders.data(for: daily, context: context, now: now)
        XCTAssertEqual(linked.status, .connected)
        XCTAssertEqual(linked.primaryValue, "XCODE")
        XCTAssertNil(linked.statusLabel)
        context.demoMode = true
        XCTAssertEqual(WidgetProviders.data(for: daily, context: context, now: now).status, .demo)
    }

    func testOldLiveDataBecomesStale() {
        let data = WidgetData(source: "Mac", status: .connected, updatedAt: now, title: "T")
        XCTAssertEqual(data.checked(at: now.addingTimeInterval(5), maxAge: 6).status, .connected)
        XCTAssertEqual(data.checked(at: now.addingTimeInterval(7), maxAge: 6).status, .stale)
        XCTAssertEqual(data.checked(at: now.addingTimeInterval(999), maxAge: 0).status, .connected)
        let demo = WidgetData(source: "s", status: .demo, updatedAt: now, title: "T")
        XCTAssertEqual(demo.checked(at: now.addingTimeInterval(999), maxAge: 1).status, .demo)
    }

    func testUnknownProviderIsAnErrorNotACrash() {
        XCTAssertEqual(WidgetProviders.data(provider: "nope", context: WidgetContext(), now: now).status, .error)
    }

    func testBatteryGaugeNeedsAReading() throws {
        let gauge = try XCTUnwrap(WidgetRegistry.widget(WidgetID.gaugeBattery))
        var context = WidgetContext()
        XCTAssertEqual(WidgetProviders.data(for: gauge, context: context, now: now).status, .error)
        context.phoneBattery = 0.8
        let data = WidgetProviders.data(for: gauge, context: context, now: now)
        XCTAssertEqual(data.status, .connected)
        XCTAssertEqual(data.progress, 0.8)
    }

    // MARK: Focus timer

    func testFocusTimerRunsPausesAndResumes() {
        var timer = FocusTimer()
        XCTAssertEqual(timer.snapshot(at: 0).remaining, 1500)
        timer.toggle(at: 100)
        XCTAssertEqual(timer.snapshot(at: 160).remaining, 1440)
        XCTAssertTrue(timer.snapshot(at: 160).isRunning)
        timer.toggle(at: 160)
        XCTAssertEqual(timer.snapshot(at: 9999).remaining, 1440)
        timer.toggle(at: 10_000)
        XCTAssertEqual(timer.snapshot(at: 10_040).remaining, 1400)
    }

    func testFocusTimerMovesThroughBreaksAndCountsSessions() {
        var timer = FocusTimer(focusMinutes: 25, breakMinutes: 5, longBreakMinutes: 15, sessionsPerRound: 2)
        timer.toggle(at: 0)
        var s = timer.snapshot(at: 1500 + 60)
        XCTAssertEqual(s.phase, .shortBreak)
        XCTAssertEqual(s.remaining, 240)
        XCTAssertEqual(s.completedTotal, 1)
        // focus 1500, break 300, focus 1500 -> long break starts at 3300
        s = timer.snapshot(at: 3300 + 10)
        XCTAssertEqual(s.phase, .longBreak)
        XCTAssertEqual(s.completedTotal, 2)
        XCTAssertEqual(s.sessionInRound, 2)
        XCTAssertEqual(s.remaining, 890)
    }

    func testFocusTimerLeftRunningForDaysStops() {
        var timer = FocusTimer()
        timer.toggle(at: 0)
        timer.advance(to: 500_000)
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.phase, .focus)
    }

    func testFocusTimerSkipAndResetAndStorage() throws {
        var timer = FocusTimer()
        timer.skip(at: 0)
        XCTAssertEqual(timer.phase, .shortBreak)
        XCTAssertFalse(timer.isRunning)
        timer.toggle(at: 10)
        let stored = try JSONDecoder().decode(FocusTimer.self, from: JSONEncoder().encode(timer))
        XCTAssertEqual(stored, timer)
        XCTAssertEqual(stored.snapshot(at: 70).remaining, 240)
        timer.reset()
        XCTAssertEqual(timer.snapshot(at: 70), FocusTimer().snapshot(at: 70))
    }

    // MARK: Main clock

    func testMainClockListsMacLinkAppAndTimers() throws {
        let clock = try XCTUnwrap(WidgetRegistry.widget(WidgetID.mainClock))
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        var c = WidgetContext()
        c.linked = true
        c.frontAppName = "Figma"
        c.timerSeconds = 75
        var data = WidgetProviders.data(for: clock, context: c, now: now)
        XCTAssertEqual(data.status, .connected)
        XCTAssertEqual(data.metadata.map(\.label), ["MAC", "APP", "TIMER"])
        XCTAssertEqual(data.metadata.map(\.value), ["LINKED", "FIGMA", ClockFormat.string(seconds: 75)])

        c.linked = false
        data = WidgetProviders.data(for: clock, context: c, now: now)
        XCTAssertEqual(data.metadata.map(\.value).prefix(2), ["NO LINK", "--"])
        XCTAssertEqual(data.status, .connected, "the time itself is always live")
    }

    func testAppNamesTheLCDFontCannotDrawUseTheBundleID() {
        var c = WidgetContext()
        c.frontAppName = "사진"
        c.frontAppBundleID = "com.apple.Photos"
        XCTAssertEqual(WidgetProviders.lcdAppName(c), "PHOTOS")
        c.frontAppName = "Figma"
        XCTAssertEqual(WidgetProviders.lcdAppName(c), "FIGMA")
        c.frontAppName = nil
        XCTAssertEqual(WidgetProviders.lcdAppName(c), "--")
    }

    // MARK: World clock

    func testWorldClockReadsCityTimeAndOffset() throws {
        let seoul = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        // 2026-12-05 12:00:00 UTC
        let date = Date(timeIntervalSince1970: 1_796_472_000)
        let tokyo = try XCTUnwrap(WorldClock.reading(WorldCity("Tokyo", "Asia/Tokyo"), at: date, local: seoul))
        XCTAssertEqual(tokyo.time, "21:00")
        XCTAssertEqual(tokyo.date, "SAT 05 DEC")
        XCTAssertEqual(tokyo.offset, "SAME")
        let london = try XCTUnwrap(WorldClock.reading(WorldCity("London", "Europe/London"), at: date, local: seoul))
        XCTAssertEqual(london.time, "12:00")
        XCTAssertEqual(london.offset, "-9H")
        let mumbai = try XCTUnwrap(WorldClock.reading(WorldCity("Mumbai", "Asia/Kolkata"), at: date, local: seoul))
        XCTAssertEqual(mumbai.time, "17:30")
        XCTAssertEqual(mumbai.offset, "-3:30H")
        XCTAssertNil(WorldClock.reading(WorldCity("Nowhere", "Mars/Olympus"), at: date, local: seoul))
        for city in WorldClock.cities {
            XCTAssertNotNil(TimeZone(identifier: city.timeZoneID), city.name)
        }
    }

    // MARK: Settings

    func testFreeUserNeverGetsAProWidget() {
        var settings = WidgetSettings()
        settings.select(WidgetID.focus, on: .sub)
        settings.select(WidgetID.gaugeBattery, on: .gauge)
        settings.pinned = WidgetID.worldClock
        settings.autoSwitch = true
        XCTAssertEqual(settings.effective(for: .sub, frontBundleID: "com.apple.dt.Xcode", entitlements: free).widgetId, WidgetID.daily)
        XCTAssertEqual(settings.effective(for: .gauge, entitlements: free).widgetId, WidgetID.gaugeVU)
        XCTAssertEqual(settings.effective(for: .main, entitlements: free).widgetId, WidgetID.mainClock)
        // The choice itself is kept for when they buy Pro.
        XCTAssertEqual(settings.selection(for: .sub), WidgetID.focus)
        XCTAssertEqual(settings.effective(for: .gauge, entitlements: pro).widgetId, WidgetID.gaugeBattery)
    }

    func testAutoSwitchPinAndManualHold() {
        var settings = WidgetSettings()
        settings.select(WidgetID.focus, on: .sub)
        let xcode = "com.apple.dt.Xcode"
        settings.setRule(appName: "Xcode", bundleID: xcode, widgetID: WidgetID.worldClock)
        // Off: the hand-picked widget.
        XCTAssertEqual(settings.effective(for: .sub, frontBundleID: xcode, entitlements: pro).widgetId, WidgetID.focus)
        settings.autoSwitch = true
        XCTAssertEqual(settings.effective(for: .sub, frontBundleID: xcode, entitlements: pro).widgetId, WidgetID.worldClock)
        // No rule for this app: back to the default widget.
        XCTAssertEqual(settings.effective(for: .sub, frontBundleID: "com.apple.Safari", entitlements: pro).widgetId, WidgetID.daily)
        // Picked by hand while this app is in front.
        XCTAssertEqual(settings.effective(for: .sub, frontBundleID: xcode, manualHold: true, entitlements: pro).widgetId, WidgetID.focus)
        settings.pinned = WidgetID.daily
        XCTAssertEqual(settings.effective(for: .sub, frontBundleID: xcode, entitlements: pro).widgetId, WidgetID.daily)
        // A pin follows a manual pick.
        settings.select(WidgetID.focus, on: .sub)
        XCTAssertEqual(settings.pinned, WidgetID.focus)
    }

    func testWidgetsCannotBePutOnADisplayTheyDoNotSupport() {
        var settings = WidgetSettings()
        settings.select(WidgetID.gaugeBattery, on: .sub)
        settings.select(WidgetID.daily, on: .main)
        XCTAssertEqual(settings.selection(for: .sub), WidgetID.daily)
        XCTAssertEqual(settings.selection(for: .main), WidgetID.mainClock)
        settings.select(WidgetID.focus, on: .main)
        XCTAssertEqual(settings.effective(for: .main, entitlements: pro).widgetId, WidgetID.focus)
        // The meter exists on the Desk screen only.
        settings.select(WidgetID.gaugeBattery, on: .gauge)
        XCTAssertEqual(settings.effective(for: .gauge, mode: .pocket, entitlements: pro).widgetId, WidgetID.gaugeVU)
    }

    func testOrderAndNeighbours() {
        var settings = WidgetSettings()
        XCTAssertEqual(settings.widgets(for: .sub).first?.widgetId, WidgetID.daily)
        settings.move(widget: WidgetID.worldClock, toIndex: 0)
        let ids = settings.widgets(for: .sub).map(\.widgetId)
        XCTAssertEqual(ids.count, WidgetRegistry.widgets(for: .sub).count)
        XCTAssertEqual(Array(ids.prefix(2)), [WidgetID.worldClock, WidgetID.daily])
        let last = ids[ids.count - 1]
        XCTAssertEqual(settings.neighbour(of: WidgetID.worldClock, on: .sub, by: -1), last)
        XCTAssertEqual(settings.neighbour(of: last, on: .sub, by: 1), WidgetID.worldClock)
    }

    func testSettingsSurviveStorageAndOlderFiles() throws {
        var settings = WidgetSettings()
        settings.select(WidgetID.focus, on: .sub)
        settings.styleID = "D05"
        settings.toggle(city: WorldCity("Seoul", "Asia/Seoul"))  // already three: ignored
        settings.toggle(city: WorldCity("London", "Europe/London"))
        settings.focus.toggle(at: 5)
        let stored = try JSONDecoder().decode(WidgetSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(stored, settings)
        XCTAssertEqual(stored.cities.count, 2)
        let old = try JSONDecoder().decode(WidgetSettings.self, from: Data(#"{"autoSwitch":true}"#.utf8))
        XCTAssertTrue(old.autoSwitch)
        XCTAssertEqual(old.rules, WidgetSettings.defaultRules)
        XCTAssertEqual(old.selection(for: .sub), WidgetID.daily)
    }

    // MARK: Styles

    func testStylesAreSeparateFromDataAndFollowTheTheme() {
        XCTAssertEqual(LCDStyles.all.map(\.id), ["D01", "D02", "D03", "D04", "D05", "D06", "D07", "D08"])
        XCTAssertEqual(LCDStyles.defaultStyle(forTheme: "color-pop-pearl-pink").id, "D04")
        XCTAssertEqual(LCDStyles.defaultStyle(forTheme: "unknown").id, "D01")
        XCTAssertEqual(LCDStyles.resolve(chosen: "D05", themeID: "retro-original", entitlements: free).id, "D01")
        XCTAssertEqual(LCDStyles.resolve(chosen: "D05", themeID: "retro-original", entitlements: pro).id, "D05")
        XCTAssertEqual(LCDStyles.resolve(chosen: nil, themeID: "minimal", entitlements: pro).id, "D02")
        XCTAssertEqual(LCDStyles.resolve(chosen: "D99", themeID: "minimal", entitlements: pro).id, "D02")
    }
}
