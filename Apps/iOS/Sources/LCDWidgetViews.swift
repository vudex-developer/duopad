import SwiftUI
import UIKit
import DuoPadKit

/// Everything shown on the LCDs of one screen.
///
/// Desk has three displays: the main LCD, the meter (see `GaugeLayer`) and
/// the sub LCD. Pocket and Full have one LCD, which shows the clock and a
/// short form of the sub display's widget. Swiping a display changes its
/// widget, touching and holding opens the widget settings.
struct LCDLayer: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var engine: WidgetEngine
    let kind: RetroScreenKind
    let screen: RetroScreen
    let fit: RetroFit
    let deck: DeckContext
    /// How far the camera cutout reaches into the plate from the left, in points.
    let leadingCut: CGFloat
    /// The wordmark opens settings. The LCD says so for the first seconds.
    let showTip: Bool
    let openWidgets: () -> Void

    private var mode: WidgetMode { WidgetMode(rawValue: kind.rawValue) ?? .desk }
    private var u: CGFloat { fit.unit }

    var body: some View {
        let look = engine.look(for: model)
        // One tick a second redraws the LCD text. The level bars and the
        // meter have their own, faster feed.
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            ZStack {
                switch kind {
                case .pocket: pocket(now: timeline.date, look: look)
                case .full: full(now: timeline.date, look: look)
                case .desk: desk(now: timeline.date, look: look)
                }
            }
        }
        .foregroundStyle(look.ink)
        .environment(\.lcdLook, look)
    }

    /// The painted glass of an LCD. Where the theme has measured its glass
    /// window (`lcd_glass.json`), the glass covers exactly that; otherwise
    /// it starts from the layout rect and reaches over the lit edges.
    @ViewBuilder
    private func glass(_ key: String, _ rect: [Double]) -> some View {
        if let window = window(key) {
            LCDGlass(unit: u, exact: true).place(fit.rect(window))
        } else {
            LCDGlass(unit: u, exact: false).place(fit.rect(rect))
        }
    }

    private func window(_ key: String) -> [Double]? {
        LCDGlassWindows.rect(theme: WidgetTheme.activeID, screen: kind.rawValue, lcd: key)
    }

    private var playingLabel: String { showTip ? "TAP VU:DECK LOGO = SETUP" : "NOW PLAYING" }

    private func timerText(_ now: Date) -> String {
        ClockFormat.string(seconds: model.timerSeconds(at: now))
    }

    private func swipe(_ display: WidgetDisplay) -> (Int) -> Void {
        { step in engine.swipe(display, by: step, mode: mode, model: model) }
    }

    /// A tap on a widget: a preview leads to Pro, the focus timer starts
    /// and pauses, Daily Status starts and pauses the Mac timer.
    private func tap(_ shown: WidgetEngine.Shown, timerAlways: Bool) {
        if shown.isPreview {
            deck.openPro()
        } else if shown.widget.rendererId == "focus" {
            engine.toggleFocus()
        } else if shown.widget.rendererId == "daily", timerAlways || model.timerIsActive {
            model.timer(.toggle)
        }
    }

    /// The one-line form of a widget, for the Pocket and Full LCDs.
    private func brief(_ shown: WidgetEngine.Shown, _ data: WidgetData) -> String {
        switch shown.widget.rendererId {
        case "worldclock": return "\(data.title) \(data.primaryValue)"
        default: return "\(shown.widget.shortName) \(data.primaryValue)\(data.unit)"
        }
    }

    // MARK: Pocket

    @ViewBuilder
    private func pocket(now: Date, look: LCDLook) -> some View {
        if let rect = screen.lcds["lcd"] {
            let shown = engine.shown(.sub, mode: mode, model: model)
            let data = engine.data(for: shown, model: model, now: now)
            glass("lcd", rect)
            HStack(spacing: (leadingCut > 0 ? 16 : 26) * u) {
                LCDBig(text: LCDTime.clock(now), size: 104 * u)
                VStack(alignment: .leading, spacing: 0) {
                    if shown.widget.rendererId == "daily" {
                        if model.timerIsActive && !showTip {
                            // The small LCD has one spare line, so the
                            // timer takes it over while it is in use.
                            Text("TIMER").font(look.font(30 * u)).lineLimit(1)
                            Text(timerText(now)).font(look.font(44 * u)).lineLimit(1)
                        } else {
                            Text(playingLabel).font(look.font(30 * u)).lineLimit(1).minimumScaleFactor(0.5)
                            Text(model.songTitle.uppercased()).font(look.font(44 * u)).lineLimit(1).minimumScaleFactor(0.6)
                        }
                    } else {
                        HStack(spacing: 10 * u) {
                            Text(data.title).font(look.font(30 * u)).lineLimit(1).minimumScaleFactor(0.5)
                            if let tag = engine.tag(for: shown, data: data) { LCDTag(text: tag, size: 24 * u) }
                        }
                        // The line above already names the widget.
                        Text(data.primaryValue + data.unit).font(look.font(44 * u)).lineLimit(1).minimumScaleFactor(0.6)
                            .opacity(data.status == .stale ? 0.45 : 1)
                    }
                }
                Spacer(minLength: 0)
                if deck.stepCount > 1 {
                    Button(action: deck.advance) {
                        Text("\(deck.shortPageLabel) >").font(look.font(40 * u))
                            .padding(.vertical, 20 * u)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next page")
                }
            }
            .padding(.trailing, 28 * u)
            // The cover's camera sits over the left end of the LCD when
            // the phone is on its side. Start the text clear of it.
            .padding(.leading, max(28 * u, leadingCut - fit.rect(rect).minX + 8 * u))
            .lcdGestures(swipe: swipe(.sub), hold: openWidgets) { tap(shown, timerAlways: false) }
            .accessibilityHint("Swipe to change the widget. Touch and hold for widget settings.")
            .place(fit.rect(rect))
        }
    }

    // MARK: Full

    @ViewBuilder
    private func full(now: Date, look: LCDLook) -> some View {
        if let rect = screen.lcds["lcd"] {
            let shown = engine.shown(.sub, mode: mode, model: model)
            let data = engine.data(for: shown, model: model, now: now)
            glass("lcd", rect)
            HStack(spacing: 0) {
                LCDBig(text: LCDTime.clock(now), size: 66 * u)
                Spacer(minLength: 8 * u)
                Text(showTip ? "TAP LOGO = SETUP" : "APP \(model.frontAppName)").lineLimit(1)
                Spacer(minLength: 8 * u)
                if shown.widget.rendererId != "daily" {
                    // The selected widget's key figure.
                    HStack(spacing: 8 * u) {
                        Text(brief(shown, data)).lineLimit(1).opacity(data.status == .stale ? 0.45 : 1)
                        if let tag = engine.tag(for: shown, data: data) { LCDTag(text: tag, size: 24 * u) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { tap(shown, timerAlways: false) }
                    Spacer(minLength: 8 * u)
                }
                HStack(spacing: 10 * u) {
                    Text("TIMER")
                    Text(timerText(now)).lineLimit(1)
                }
                .contentShape(Rectangle())
                .onTapGesture { model.timer(.toggle) }
                .onLongPressGesture { model.timer(.reset) }
                .accessibilityHint("Tap to start or pause the timer. Touch and hold to reset it.")
                Spacer(minLength: 8 * u)
                Text(model.volumeText)
            }
            .font(look.font(36 * u))
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 26 * u)
            .lcdGestures(swipe: swipe(.sub), hold: openWidgets, tap: nil)
            // The line is long, so it keeps its margin from the glass the
            // theme measured, where that starts right of the layout rect.
            .place(fit.rect(window("lcd") ?? rect))
        }
        volumeLCD(look: look)
    }

    // MARK: Desk

    @ViewBuilder
    private func desk(now: Date, look: LCDLook) -> some View {
        if let rect = screen.lcds["lcd_main"] {
            let shown = engine.shown(.main, mode: mode, model: model)
            let data = engine.data(for: shown, model: model, now: now)
            glass("lcd_main", rect)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12 * u) {
                    Text(shown.widget.rendererId == "clock" ? look.headline : shown.widget.widgetName.uppercased())
                        .lineLimit(1)
                    if let tag = engine.tag(for: shown, data: data) { LCDTag(text: tag, size: 26 * u) }
                    Spacer()
                    Text(LCDTime.date(now)).lineLimit(1)
                }
                .font(look.font(36 * u))
                Spacer(minLength: 0)
                MainFace(shown: shown, data: data, now: now, unit: u, engine: engine)
                    .opacity(data.status == .stale ? 0.45 : 1)
                Spacer(minLength: 0)
                Line()
                    .stroke(look.ink, style: StrokeStyle(lineWidth: max(1, 4 * u), dash: [8 * u, 4 * u]))
                    .frame(height: max(1, 4 * u))
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(playingLabel).font(look.font(32 * u)).lineLimit(1).minimumScaleFactor(0.5)
                        Text(model.songTitle.uppercased()).font(look.font(50 * u)).lineLimit(1)
                    }
                    Spacer(minLength: 12 * u)
                    LCDBars(feed: model.levelFeed, unit: u)
                        .frame(width: 212 * u, height: 66 * u)
                        .padding(.bottom, 8 * u)
                }
                .padding(.top, 10 * u)
            }
            .padding(.horizontal, 26 * u)
            .padding(.vertical, 22 * u)
            .lcdGestures(swipe: swipe(.main), hold: openWidgets) { tap(shown, timerAlways: false) }
            .accessibilityHint("Swipe to change the display. Touch and hold for widget settings.")
            .place(fit.rect(rect))
        }
        if let rect = screen.lcds["lcd_side"] {
            let shown = engine.shown(.sub, mode: mode, model: model)
            let data = engine.data(for: shown, model: model, now: now)
            let widgets = engine.settings.widgets(for: .sub)
            glass("lcd_side", rect)
            VStack(alignment: .leading, spacing: 0) {
                SubFace(shown: shown, data: data, tag: engine.tag(for: shown, data: data),
                        timer: timerText(now), unit: u, engine: engine)
                // One mark per widget in the library, the current one filled.
                HStack(spacing: 6 * u) {
                    ForEach(widgets) { widget in
                        Rectangle()
                            .fill(look.ink.opacity(widget.widgetId == shown.widget.widgetId ? 1 : 0.25))
                            .frame(width: 10 * u, height: 6 * u)
                    }
                }
                .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 24 * u)
            .padding(.vertical, 18 * u)
            .lcdGestures(swipe: swipe(.sub), hold: openWidgets) { tap(shown, timerAlways: true) }
            .accessibilityLabel(shown.widget.widgetName)
            .accessibilityHint("Swipe to change the widget. Touch and hold for widget settings.")
            .place(fit.rect(window("lcd_side") ?? rect))
        }
        volumeLCD(look: look)
    }

    /// The small VOL display under the volume control (Desk, and Full Deck
    /// with Dark Soft Touch's upright fader).
    @ViewBuilder
    private func volumeLCD(look: LCDLook) -> some View {
        if let rect = screen.lcds["lcd_volume"] {
            glass("lcd_volume", rect)
            Text(model.volumeText)
                .font(look.font(62 * u))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .allowsHitTesting(false)
                .place(fit.rect(rect))
        }
    }
}

// MARK: - Main display faces

/// The large middle part of the main LCD.
private struct MainFace: View {
    @Environment(\.lcdLook) private var look
    let shown: WidgetEngine.Shown
    let data: WidgetData
    let now: Date
    let unit: CGFloat
    let engine: WidgetEngine

    var body: some View {
        let u = unit
        switch shown.widget.rendererId {
        case "clock":
            // The time on the left, what the app knows on the right.
            HStack(alignment: .center, spacing: 20 * u) {
                if look.style.treatment == .analog {
                    AnalogClock(now: now).frame(width: 300 * u, height: 300 * u)
                } else {
                    LCDBig(text: LCDTime.clock(now), size: 200 * u).padding(.leading, 22 * u)
                }
                // The column takes the rest of the width, so it reaches
                // the right edge of the glass.
                VStack(alignment: .leading, spacing: 8 * u) {
                    ForEach(data.metadata, id: \.self) { field in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(field.label).font(look.font(30 * u)).opacity(0.7)
                            Text(field.value).font(look.font(46 * u))
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        case "focus":
            VStack(alignment: .leading, spacing: 6 * u) {
                HStack(alignment: .firstTextBaseline, spacing: 20 * u) {
                    Text(data.title).font(look.font(48 * u))
                    Text(data.secondaryValue).font(look.font(36 * u))
                }
                LCDBig(text: data.primaryValue, size: 190 * u)
                LCDBar(value: data.progress ?? 0, unit: u).frame(height: 16 * u)
                FocusButtons(engine: engine, running: engine.settings.focus.isRunning, size: 34 * u, unit: u, showsSkip: true)
                    .disabled(shown.isPreview)
            }
        case "worldclock":
            VStack(alignment: .leading, spacing: 10 * u) {
                HStack(alignment: .firstTextBaseline, spacing: 18 * u) {
                    Text(data.title).font(look.font(48 * u)).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(data.secondaryValue).font(look.font(32 * u)).lineLimit(1)
                }
                LCDBig(text: data.primaryValue, size: 160 * u)
                ForEach(data.metadata, id: \.self) { field in
                    HStack {
                        Text(field.label).lineLimit(1)
                        Spacer(minLength: 8 * u)
                        Text(field.value).lineLimit(1)
                    }
                    .font(look.font(44 * u))
                }
            }
        default:
            VStack(alignment: .leading, spacing: 8 * u) {
                Text(data.title).font(look.font(40 * u)).lineLimit(1)
                Text(data.primaryValue + data.unit).font(look.font(110 * u)).lineLimit(1).minimumScaleFactor(0.4)
                if !data.secondaryValue.isEmpty {
                    Text(data.secondaryValue).font(look.font(48 * u)).lineLimit(1).minimumScaleFactor(0.5)
                }
                if let progress = data.progress { LCDBar(value: progress, unit: u).frame(height: 16 * u) }
                ForEach(data.metadata.prefix(2), id: \.self) { field in
                    Text("\(field.label)  \(field.value)").font(look.font(36 * u)).lineLimit(1)
                }
            }
        }
    }
}

// MARK: - Sub display faces

/// One line or figure of a sub LCD layout.
private enum LCDBlock: Hashable {
    /// Small capitals above a value.
    case label(String)
    case value(String, CGFloat)
    /// A dashed rule between groups.
    case divider
    /// A name on the left and its value on the right.
    case row(String, String)
    /// A named percentage with a bar under it.
    case meter(String, String, Double)
    /// A bar of segments.
    case segments(Double)
    /// A word in reverse, for a state that matters: MUTED.
    case badge(String)
    case symbol(String)
    case spacer
}

/// A widget on the tall sub LCD.
///
/// Each widget is a short list of blocks built from its `WidgetData`, so
/// all of them share one look, and a new widget needs only a new list.
private struct SubFace: View {
    @Environment(\.lcdLook) private var look
    let shown: WidgetEngine.Shown
    let data: WidgetData
    let tag: String?
    /// The Mac timer as text, for Daily Status.
    let timer: String
    let unit: CGFloat
    let engine: WidgetEngine

    private func field(_ label: String) -> String {
        data.metadata.first { $0.label == label }?.value ?? "--"
    }

    private static func fraction(_ percent: String) -> Double {
        (Double(percent.trimmingCharacters(in: CharacterSet(charactersIn: "% "))) ?? 0) / 100
    }

    private var blocks: [LCDBlock] {
        let d = data
        let figure = d.primaryValue + d.unit
        let rows: [LCDBlock] = d.metadata.map { LCDBlock.row($0.label, $0.value) }
        var list: [LCDBlock] = []
        switch shown.widget.dataProviderId {
        case "daily":
            list = [.label(d.title), .value(d.primaryValue, 50), .divider,
                    .label("MAC"), .value(field("LINK"), 34), .divider, .spacer,
                    .label("TIMER"), .value(timer, 60)]
        case "calendar":
            list = [.label(d.title), .value(d.primaryValue, 64), .value(d.secondaryValue, 32), .divider, .spacer]
            list.append(contentsOf: rows)
        case "system":
            let meters: [LCDBlock] = d.metadata.map { LCDBlock.meter($0.label, $0.value, Self.fraction($0.value)) }
            list = [.label(d.title)]
            list.append(contentsOf: meters.prefix(3))
            list.append(.divider)
            list.append(contentsOf: meters.dropFirst(3))
        case "focus":
            let focusing = d.title == "FOCUS"
            list = [.label("FOCUS MODE"), .symbol(focusing ? "moon.fill" : "cup.and.saucer.fill"),
                    .label(focusing ? "FOCUS TIME" : d.title), .value(d.primaryValue, 68),
                    .segments(d.progress ?? 0), .row(d.secondaryValue, field("STATE")), .spacer]
        case "render":
            list = [.label("JOB"), .value(d.secondaryValue, 40), .divider,
                    .label(d.title), .value(figure, 76), .segments(d.progress ?? 0), .spacer,
                    .label("REMAINING"), .value(field("REMAINING"), 60)]
        case "meeting":
            list = [.label(d.title), .value(d.secondaryValue, 50), .divider,
                    .label("MICROPHONE"), .badge(field("MICROPHONE")), .row("CAMERA", field("CAMERA")), .spacer,
                    .label("ELAPSED"), .value(d.primaryValue, 60)]
        case "notification":
            list = [.label(d.title), .value(d.primaryValue, 76), .label(d.secondaryValue), .divider]
            list.append(contentsOf: rows.dropLast())
            list.append(contentsOf: [.divider, .spacer, .label("LAST UPDATE"), .value(field("LAST UPDATE"), 44)])
        case "developer":
            list = [.label("PROJECT"), .value(d.secondaryValue, 44), .divider,
                    .label(d.title), .value(figure, 70), .segments(d.progress ?? 0), .spacer]
            list.append(contentsOf: rows)
        case "worldclock":
            list = [.label(d.title), .value(d.primaryValue, 76), .label(d.secondaryValue), .divider, .spacer]
            list.append(contentsOf: rows)
        default:
            list = [.label(d.title), .value(figure, 70)]
            if let progress = d.progress { list.append(.segments(progress)) }
            if !d.secondaryValue.isEmpty { list.append(.label(d.secondaryValue)) }
            list.append(.spacer)
            list.append(contentsOf: rows.prefix(3))
        }
        return list
    }

    var body: some View {
        let u = unit
        let list = blocks
        VStack(alignment: .leading, spacing: 4 * u) {
            ForEach(Array(list.enumerated()), id: \.offset) { index, block in
                if index == 0, let tag {
                    // The first line shares its row with the data status.
                    HStack(spacing: 6 * u) {
                        view(block)
                        Spacer(minLength: 0)
                        LCDTag(text: tag, size: 22 * u)
                    }
                } else {
                    view(block)
                }
            }
            if shown.widget.rendererId == "focus" {
                FocusButtons(engine: engine, running: engine.settings.focus.isRunning, size: 28 * u, unit: u, showsSkip: false)
                    .disabled(shown.isPreview)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(data.status == .stale ? 0.45 : 1)
    }

    @ViewBuilder
    private func view(_ block: LCDBlock) -> some View {
        let u = unit
        switch block {
        case .label(let text):
            Text(text).font(look.font(30 * u)).lineLimit(1).minimumScaleFactor(0.5)
        case .value(let text, let size):
            Text(text).font(look.font(size * u).weight(.bold)).lineLimit(1).minimumScaleFactor(0.4)
        case .divider:
            Line()
                .stroke(look.ink.opacity(0.7), style: StrokeStyle(lineWidth: max(1, 2 * u), dash: [6 * u, 4 * u]))
                .frame(height: max(1, 2 * u))
                .padding(.vertical, 4 * u)
        case .row(let label, let value):
            HStack(spacing: 4 * u) {
                Text(label).lineLimit(1)
                Spacer(minLength: 0)
                Text(value).lineLimit(1)
            }
            .font(look.font(30 * u))
            .minimumScaleFactor(0.5)
        case .meter(let label, let value, let fraction):
            VStack(spacing: 2 * u) {
                HStack {
                    Text(label).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(value).lineLimit(1)
                }
                .font(look.font(30 * u))
                ZStack(alignment: .leading) {
                    Rectangle().fill(look.ink.opacity(0.22))
                    GeometryReader { geo in
                        Rectangle().fill(look.ink).frame(width: geo.size.width * CGFloat(min(1, max(0, fraction))))
                    }
                }
                .frame(height: 12 * u)
            }
        case .segments(let fraction):
            HStack(spacing: 3 * u) {
                ForEach(0..<12, id: \.self) { i in
                    Rectangle().fill(look.ink.opacity(Double(i) < fraction * 12 ? 1 : 0.22))
                }
            }
            .frame(height: 16 * u)
            .padding(.vertical, 3 * u)
        case .badge(let text):
            Text(text)
                .font(look.font(32 * u))
                .lineLimit(1)
                .foregroundStyle(look.paper)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2 * u)
                .background(RoundedRectangle(cornerRadius: 3 * u).fill(look.ink))
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 44 * u))
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        case .spacer:
            Spacer(minLength: 0)
        }
    }
}

private struct FocusButtons: View {
    let engine: WidgetEngine
    let running: Bool
    let size: CGFloat
    let unit: CGFloat
    let showsSkip: Bool

    var body: some View {
        HStack(spacing: 10 * unit) {
            LCDButton(title: running ? "PAUSE" : "START", size: size, unit: unit) { engine.toggleFocus() }
            LCDButton(title: "RESET", size: size, unit: unit) { engine.resetFocus() }
            if showsSkip {
                LCDButton(title: "SKIP", size: size, unit: unit) { engine.skipFocus() }
            }
        }
    }
}

// MARK: - Gauge

/// The meter on the Desk screen. The needle follows the gauge widget's
/// value. The VU meter is fed about twenty times a second by the Mac's
/// audio level, every other gauge once a second by its provider.
struct GaugeLayer: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var engine: WidgetEngine
    let meter: RetroScreen.Meter
    let fit: RetroFit
    let deck: DeckContext
    let openWidgets: () -> Void

    var body: some View {
        let shown = engine.shown(.gauge, mode: .desk, model: model)
        let hub = fit.point(meter.hub)
        let length = fit.length(meter.length)
        // The meter window, measured on the render against the needle.
        let window = CGRect(x: hub.x - length * 1.06, y: hub.y - length * 1.34, width: length * 2.12, height: length * 1.45)
        let drawn = meter.faceRect != nil
        let isVU = shown.widget.widgetId == WidgetID.gaugeVU && !shown.isPreview
        ZStack {
            if drawn {
                MeterFace(meter: meter, fit: fit, title: isVU ? "VU" : nil)
            }
            if isVU {
                RetroNeedle(meter: meter, fit: fit, feed: model.levelFeed)
                if drawn { MeterHub(meter: meter, fit: fit) }
                if model.showsDemoLabels { note("DEMO", hub: hub, length: length) }
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let data = engine.data(for: shown, model: model, now: timeline.date)
                    ZStack {
                        // The plate has "VU" printed on it. Cover it with
                        // this gauge's own name. Most themes print it left
                        // of the hub; a theme that differs lists the places.
                        let spots = drawn ? [] : meter.labels.map { $0.map { fit.rect($0) } }
                            ?? [CGRect(x: hub.x - length * 0.89, y: hub.y - length * 0.21,
                                       width: length * 0.62, height: length * 0.3)]
                        if drawn {
                            MeterTitle(meter: meter, fit: fit, title: data.title)
                        }
                        ForEach(Array(spots.enumerated()), id: \.offset) { index, spot in
                            Text(index == 0 ? data.title : "")
                                .font(Retro.legendFont(min(length * 0.2, spot.height * 0.7)))
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .foregroundStyle(Retro.legend)
                                .frame(width: spot.width, height: spot.height)
                                .background(RoundedRectangle(cornerRadius: spot.height * 0.2)
                                    .fill(meter.face.map { Color(hex: $0) } ?? Retro.body)
                                    .blur(radius: max(1, spot.height * 0.08)))
                                .position(x: spot.midX, y: spot.midY)
                        }
                        if let tag = shown.isPreview ? "PREVIEW" : data.statusLabel {
                            note(tag, hub: hub, length: length)
                        }
                        GaugeNeedle(meter: meter, fit: fit, value: data.status == .stale ? 0 : (data.progress ?? 0))
                        if drawn { MeterHub(meter: meter, fit: fit) }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("\(shown.widget.widgetName) gauge")
                    .accessibilityValue("\(data.primaryValue)\(data.unit) \(data.statusLabel ?? "")")
                }
            }
            Color.clear
                .lcdGestures(swipe: { engine.swipe(.gauge, by: $0, mode: .desk, model: model) }, hold: openWidgets) {
                    if shown.isPreview { deck.openPro() }
                }
                .accessibilityHint("Swipe to change the gauge. Touch and hold for widget settings.")
                .place(window)
        }
    }

    /// A small printed note to the right of the hub.
    private func note(_ text: String, hub: CGPoint, length: CGFloat) -> some View {
        Text(text)
            .font(Retro.legendFont(length * 0.12))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(Retro.legend.opacity(0.75))
            .frame(width: length * 0.7)
            .position(x: hub.x + length * 0.6, y: hub.y - length * 0.04)
            .allowsHitTesting(false)
    }
}

/// The meter's scale, drawn sharp over a blank face: an arc through the
/// needle's sweep, a tick every 5% (longer every 25%), and the red zone
/// over the top quarter. The renders printed it soft and uneven.
struct MeterFace: View {
    let meter: RetroScreen.Meter
    let fit: RetroFit
    /// The name printed on the face; nil when another view prints it.
    let title: String?

    var body: some View {
        let hub = fit.point(meter.hub)
        let radius = meter.scaleRadius(fit)
        let ink = Retro.legend
        let zone = meter.zone.map { Color(hex: $0) } ?? Retro.accent
        // Angles in the layout are from straight up, clockwise.
        let at = { (t: Double) in Angle.degrees(meter.minAngle + t * (meter.maxAngle - meter.minAngle) - 90) }
        ZStack {
            if let rect = meter.faceRect {
                Image(uiImage: Retro.image("desk_meter_face"))
                    .resizable()
                    .interpolation(.high)
                    .place(fit.rect(rect))
            }
            // Red zone: a band just outside the arc, over the top 25%.
            Path { p in
                p.addArc(center: hub, radius: radius * 1.085, startAngle: at(0.75), endAngle: at(1), clockwise: false)
            }
            .stroke(zone, style: StrokeStyle(lineWidth: radius * 0.12, lineCap: .butt))
            Path { p in
                p.addArc(center: hub, radius: radius, startAngle: at(0), endAngle: at(1), clockwise: false)
            }
            .stroke(ink, style: StrokeStyle(lineWidth: max(1, radius * 0.03), lineCap: .round))
            Path { p in
                for i in 0...20 {
                    let angle = at(Double(i) / 20).radians
                    let r1 = radius * (i % 5 == 0 ? 1.19 : 1.1)
                    p.move(to: CGPoint(x: hub.x + cos(angle) * radius, y: hub.y + sin(angle) * radius))
                    p.addLine(to: CGPoint(x: hub.x + cos(angle) * r1, y: hub.y + sin(angle) * r1))
                }
            }
            .stroke(ink, style: StrokeStyle(lineWidth: max(0.75, radius * 0.022), lineCap: .round))
            if let title {
                MeterTitle(meter: meter, fit: fit, title: title)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The gauge's name on the face: low on the left, under the line the needle
/// rests on (about 20 degrees above the horizontal, so it never crosses the
/// name), or under the hub on a theme whose arc reaches down beside the hub
/// (it lists label spots).
struct MeterTitle: View {
    let meter: RetroScreen.Meter
    let fit: RetroFit
    let title: String

    var body: some View {
        let hub = fit.point(meter.hub)
        let radius = meter.scaleRadius(fit)
        let below = meter.labels != nil
        let spot = below
            ? CGRect(x: hub.x - radius * 0.4, y: hub.y + radius * 0.12, width: radius * 0.8, height: radius * 0.24)
            : CGRect(x: hub.x - radius * 1.0, y: hub.y - radius * 0.08, width: radius * 0.6, height: radius * 0.22)
        Text(title)
            .font(Retro.legendFont(spot.height * 0.8))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(Retro.legend)
            .frame(width: spot.width, height: spot.height)
            .position(x: spot.midX, y: spot.midY)
            .allowsHitTesting(false)
    }
}

/// The needle's pivot cap, over the needle.
struct MeterHub: View {
    let meter: RetroScreen.Meter
    let fit: RetroFit

    var body: some View {
        let r = meter.scaleRadius(fit) * 0.1
        Circle()
            .fill(RadialGradient(colors: [Color(white: 0.42), Color(white: 0.08)],
                                 center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: r * 1.2))
            .frame(width: r * 2, height: r * 2)
            .shadow(color: .black.opacity(0.3), radius: r * 0.3, y: r * 0.15)
            .position(fit.point(meter.hub))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension RetroScreen.Meter {
    /// The drawn scale's radius: as large as the face allows round the hub.
    /// Without a face rect, the render's own needle length.
    func scaleRadius(_ fit: RetroFit) -> CGFloat {
        guard let rect = faceRect else { return fit.length(length) }
        let face = fit.rect(rect)
        let hub = fit.point(self.hub)
        return min(face.width * 0.42, (hub.y - face.minY) * 0.78)
    }

    /// How long a needle is: just past the arc when the scale is drawn.
    func needleLength(_ fit: RetroFit) -> CGFloat {
        faceRect == nil ? fit.length(length) : scaleRadius(fit) * 1.04
    }
}

private struct GaugeNeedle: View {
    let meter: RetroScreen.Meter
    let fit: RetroFit
    let value: Double

    var body: some View {
        let length = meter.needleLength(fit)
        let shown = min(1, max(0, value))
        Capsule()
            .fill(Retro.legend)
            .frame(width: max(1.5, 5 * fit.unit), height: length)
            .offset(y: -length / 2)
            .rotationEffect(.degrees(meter.minAngle + shown * (meter.maxAngle - meter.minAngle)))
            .animation(.easeInOut(duration: 0.6), value: shown)
            .frame(width: 1, height: 1)
            .position(fit.point(meter.hub))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - LCD pieces

enum LCDTime {
    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    private static let clockFormat = formatter("HH:mm")
    private static let dateFormat = formatter("EEE dd MMM")

    static func clock(_ date: Date) -> String { clockFormat.string(from: date) }
    static func date(_ date: Date) -> String { dateFormat.string(from: date).uppercased() }
}

/// The glass of a style that is not the theme's own, painted over the
/// artwork's glass. Draws nothing for the theme's own style.
struct LCDGlass: View {
    @Environment(\.lcdLook) private var look
    let unit: CGFloat
    /// The rect is the measured glass window, so the glass fills it as is.
    var exact = false

    var body: some View {
        if look.paintsGlass {
            RoundedRectangle(cornerRadius: 12 * unit)
                .fill(look.paper)
                .overlay {
                    if look.style.treatment == .dots {
                        // A fine dark grid makes the glass read as dots.
                        Canvas { context, size in
                            let step = max(2, 7 * unit)
                            var path = Path()
                            var x = step
                            while x < size.width {
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: size.height))
                                x += step
                            }
                            var y = step
                            while y < size.height {
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: size.width, y: y))
                                y += step
                            }
                            context.stroke(path, with: .color(.black.opacity(0.45)), lineWidth: max(0.5, 1.5 * unit))
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12 * unit))
                    }
                }
                // The layout rect stops where the flat glass does. The
                // rendered glass goes on past it on the lit right and bottom
                // edges, so the painted glass reaches over that edge too.
                // A measured window needs none of this.
                .padding(.top, exact ? 0 : 2 * unit)
                .padding(.leading, exact ? 0 : 2 * unit)
                .padding(.trailing, exact ? 0 : -Self.litEdge * unit)
                .padding(.bottom, exact ? 0 : -Self.litEdge * unit)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// How far the rendered glass reaches past the rect on the lit edges,
    /// in source pixels, measured on the Retro and Minimal plates.
    static let litEdge: CGFloat = 11
}

/// Glass windows measured on a theme's plates, kept by hand in
/// `Themes/<id>/lcd_glass.json` as `{ "desk": { "lcd_main": [x, y, w, h] } }`
/// in the same 0...1 units as `layout.json`. Kept apart from `layout.json`
/// because that file is generated. A theme without the file, or an LCD
/// missing from it, uses its layout rect and `LCDGlass.litEdge`.
@MainActor
enum LCDGlassWindows {
    private static var cache: [String: [String: [String: [Double]]]] = [:]

    static func rect(theme: String, screen: String, lcd: String) -> [Double]? {
        let windows: [String: [String: [Double]]]
        if let cached = cache[theme] {
            windows = cached
        } else {
            if let folder = ThemeStore.folder(for: theme),
               let data = try? Data(contentsOf: folder.appendingPathComponent("lcd_glass.json")),
               let decoded = try? JSONDecoder().decode([String: [String: [Double]]].self, from: data) {
                windows = decoded
            } else {
                windows = [:]
            }
            cache[theme] = windows
        }
        guard let rect = windows[screen]?[lcd], rect.count == 4 else { return nil }
        return rect
    }
}

/// Large figures. In a tile style each figure sits on its own split tile.
struct LCDBig: View {
    @Environment(\.lcdLook) private var look
    let text: String
    let size: CGFloat

    var body: some View {
        if look.style.treatment == .tiles {
            HStack(spacing: size * 0.05) {
                ForEach(Array(text.enumerated()), id: \.offset) { _, character in
                    if character == ":" {
                        Text(":").font(look.font(size * 0.8))
                    } else {
                        Text(String(character))
                            .font(look.font(size * 0.8))
                            .frame(width: size * 0.42)
                            .padding(.vertical, size * 0.03)
                            .background(RoundedRectangle(cornerRadius: size * 0.06).fill(look.ink.opacity(0.14)))
                            .overlay(Rectangle().fill(look.paper).frame(height: max(1, size * 0.015)))
                    }
                }
            }
            .lineLimit(1)
            .fixedSize()
            .accessibilityElement()
            .accessibilityLabel(text)
        } else {
            Text(text).font(look.font(size)).lineLimit(1).fixedSize()
        }
    }
}

/// A short label in reverse, for data that is not live: DEMO, NO LINK, STALE.
struct LCDTag: View {
    @Environment(\.lcdLook) private var look
    let text: String
    let size: CGFloat

    var body: some View {
        Text(text)
            .font(look.font(size))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(look.paper)
            .padding(.horizontal, size * 0.25)
            // A shape, not a bare colour: a colour background spreads into
            // the safe area next to it, which on the cover screen is the
            // strip beside the camera.
            .background(Rectangle().fill(look.ink))
    }
}

struct LCDBar: View {
    @Environment(\.lcdLook) private var look
    let value: Double
    let unit: CGFloat

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().stroke(look.ink, lineWidth: max(1, 2 * unit))
                Rectangle().fill(look.ink)
                    .frame(width: geo.size.width * CGFloat(min(1, max(0, value))))
            }
        }
        .accessibilityHidden(true)
    }
}

struct LCDButton: View {
    @Environment(\.lcdLook) private var look
    let title: String
    let size: CGFloat
    let unit: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(look.font(size))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8 * unit)
                .padding(.vertical, 2 * unit)
                .overlay(Rectangle().stroke(look.ink, lineWidth: max(1, 2 * unit)))
                // A larger touch area than the drawn box.
                .padding(6 * unit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The audio level strip on the LCD: the Mac's audio output by frequency
/// band, low notes on the left. Bars, or one line in a wave style.
struct LCDBars: View {
    @Environment(\.lcdLook) private var look
    @ObservedObject var feed: LevelFeed
    let unit: CGFloat
    private static let count = SpectrumAnalyzer.defaultBandCount

    /// Whatever number of bands arrived, spread across the bars.
    private func value(_ i: Int, _ bands: [Double]) -> CGFloat {
        bands.isEmpty ? 0 : CGFloat(bands[min(bands.count - 1, i * bands.count / Self.count)])
    }

    var body: some View {
        let bands = feed.levels.bands
        Group {
            if look.style.levels == .wave {
                GeometryReader { geo in
                    Path { path in
                        for i in 0..<Self.count {
                            // Alternate bands swing up and down from the middle.
                            let swing = value(i, bands) * (i % 2 == 0 ? -1 : 1)
                            let point = CGPoint(x: geo.size.width * CGFloat(i) / CGFloat(Self.count - 1),
                                                y: geo.size.height * (0.5 + 0.5 * swing))
                            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                        }
                    }
                    .stroke(look.ink, style: StrokeStyle(lineWidth: max(1, 4 * unit), lineJoin: .round))
                }
            } else {
                HStack(alignment: .bottom, spacing: 6 * unit) {
                    ForEach(0..<Self.count, id: \.self) { i in
                        // A style with an accent colour uses it for the high bands.
                        Rectangle().fill(i >= Self.count - 4 ? look.accent : look.ink)
                            .scaleEffect(y: max(0.08, value(i, bands)), anchor: .bottom)
                    }
                }
            }
        }
        .animation(.linear(duration: 0.07), value: bands)
        .accessibilityHidden(true)
    }
}

/// The clock as a dial with hands, for the analog style.
struct AnalogClock: View {
    @Environment(\.lcdLook) private var look
    let now: Date

    var body: some View {
        let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        let second = Double(parts.second ?? 0)
        let minute = Double(parts.minute ?? 0) + second / 60
        let hour = Double((parts.hour ?? 0) % 12) + minute / 60
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(Color.white.opacity(0.55))
                Circle().stroke(look.ink.opacity(0.35), lineWidth: max(1, side * 0.012))
                ForEach(0..<12, id: \.self) { i in
                    Capsule().fill(look.ink)
                        .frame(width: max(1, side * 0.012), height: side * 0.06)
                        .offset(y: -side * 0.41)
                        .rotationEffect(.degrees(Double(i) * 30))
                }
                hand(length: side * 0.26, width: side * 0.035, colour: look.ink).rotationEffect(.degrees(hour * 30))
                hand(length: side * 0.38, width: side * 0.022, colour: look.ink).rotationEffect(.degrees(minute * 6))
                hand(length: side * 0.4, width: side * 0.008, colour: look.accent).rotationEffect(.degrees(second * 6))
                Circle().fill(look.ink).frame(width: side * 0.06, height: side * 0.06)
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .accessibilityElement()
        .accessibilityLabel(LCDTime.clock(now))
    }

    private func hand(length: CGFloat, width: CGFloat, colour: Color) -> some View {
        Capsule().fill(colour)
            .frame(width: max(1, width), height: length)
            .offset(y: -length / 2)
    }
}

extension View {
    /// The gestures every display shares: a sideways swipe steps through
    /// widgets (left is next), touch and hold opens the settings.
    func lcdGestures(swipe: @escaping (Int) -> Void, hold: @escaping () -> Void, tap: (() -> Void)?) -> some View {
        contentShape(Rectangle())
            .onTapGesture { tap?() }
            .onLongPressGesture(minimumDuration: 0.5) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                hold()
            }
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                let dx = drag.translation.width, dy = drag.translation.height
                guard abs(dx) > 40, abs(dx) > abs(dy) * 1.5 else { return }
                swipe(dx < 0 ? 1 : -1)
            })
    }
}
