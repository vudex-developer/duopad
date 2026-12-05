import SwiftUI
import UIKit
import DuoPadKit

/// One rendered screen with its live parts on top: keycaps, LCD text, dial
/// pointer, faders, meter needle, link lamp and page controls.
struct RetroDeckView: View {
    @EnvironmentObject private var model: AppModel
    let kind: RetroScreenKind
    let deck: DeckContext
    /// The screen's leading safe-area inset. This view fills the screen, so
    /// it cannot read the inset itself.
    var leadingInset: CGFloat = 0
    /// Space that may be left free at the top, for the cover camera when the
    /// folded phone is upright. The whole screen image moves down, but only
    /// by the height it does not need at its own proportions.
    var topInset: CGFloat = 0
    /// The wordmark opens settings. Say so on the LCD for the first seconds.
    @State private var showTip = true

    var body: some View {
        GeometryReader { geo in
            if let screen = RetroLayout.screen(kind) {
                let natural = geo.size.width * CGFloat(screen.size[1]) / CGFloat(max(screen.size[0], 1))
                let band = min(topInset, max(0, geo.size.height - natural))
                let fit = RetroFit(screen: screen, in: CGSize(width: geo.size.width, height: geo.size.height - band))
                ZStack {
                    Image(uiImage: Retro.image("\(kind.rawValue)_plate"))
                        .resizable()
                        .interpolation(.high)
                        .accessibilityHidden(true)
                    RetroKeys(kind: kind, screen: screen, fit: fit, deck: deck)
                    lcds(screen, fit, leadingCut: max(0, leadingInset - (geo.size.width - fit.size.width) / 2))
                    if let dial = screen.dial {
                        RetroDialLayer(dial: dial, fit: fit, value: model.volumeBinding)
                    }
                    ForEach(screen.faders, id: \.id) { fader in
                        RetroFaderLayer(kind: kind, fader: fader, fit: fit,
                                        value: fader.id == "brightness" ? brightness : model.volumeBinding,
                                        label: fader.id == "brightness" ? "Screen brightness" : "Volume")
                    }
                    if let meter = screen.vu {
                        RetroNeedle(meter: meter, fit: fit, feed: model.levelFeed)
                    }
                    link(screen, fit)
                    pageControls(screen, fit)
                    if let brand = screen.brand {
                        Button(action: deck.openSettings) { Color.clear.contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Settings")
                            .place(fit.rect(brand).insetBy(dx: -6, dy: -8))
                    }
                }
                .frame(width: fit.size.width, height: fit.size.height)
                .coordinateSpace(name: RetroSpace.name)
                .position(x: geo.size.width / 2, y: band + (geo.size.height - band) / 2)
            } else {
                // The artwork is part of the app, so this only shows if a
                // build left the Retro resources out.
                Text("The screen artwork for this theme is missing")
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.black)
        .ignoresSafeArea()
        .task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            showTip = false
        }
    }

    private var playingLabel: String { showTip ? "TAP VU:DECK LOGO = SETUP" : "NOW PLAYING" }

    /// This phone's own screen brightness. It does not touch the Mac's display.
    private var brightness: Binding<Double> {
        Binding(get: { Double(UIScreen.main.brightness) },
                set: { UIScreen.main.brightness = CGFloat($0); model.objectWillChange.send() })
    }

    // MARK: LCDs

    @ViewBuilder
    /// `leadingCut` is how far the camera cutout or a rounded corner reaches
    /// into the plate from its left edge, in points.
    private func lcds(_ screen: RetroScreen, _ fit: RetroFit, leadingCut: CGFloat) -> some View {
        let u = fit.unit
        switch kind {
        case .pocket:
            if let rect = screen.lcds["lcd"] {
                HStack(spacing: (leadingCut > 0 ? 16 : 26) * u) {
                    RetroClock(size: 104 * u)
                    VStack(alignment: .leading, spacing: 0) {
                        if model.timerIsActive && !showTip {
                            // The small LCD has one spare line, so the
                            // timer takes it over while it is in use.
                            Group {
                                Text("TIMER").font(Retro.lcdFont(30 * u)).lineLimit(1)
                                RetroTimer(size: 44 * u)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { model.timer(.toggle) }
                            .onLongPressGesture { model.timer(.reset) }
                        } else {
                            Text(playingLabel).font(Retro.lcdFont(30 * u)).lineLimit(1).minimumScaleFactor(0.5)
                            Text(model.songTitle.uppercased()).font(Retro.lcdFont(44 * u)).lineLimit(1).minimumScaleFactor(0.6)
                        }
                    }
                    Spacer(minLength: 0)
                    if deck.stepCount > 1 {
                        Button(action: deck.advance) {
                            Text("\(deck.shortPageLabel) >").font(Retro.lcdFont(40 * u))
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
                .foregroundStyle(Retro.ink)
                .place(fit.rect(rect))
            }
        case .full:
            if let rect = screen.lcds["lcd"] {
                HStack(spacing: 0) {
                    RetroClock(size: 66 * u)
                    Spacer(minLength: 8 * u)
                    Text(showTip ? "TAP LOGO = SETUP" : "APP \(model.frontAppName)").lineLimit(1)
                    Spacer(minLength: 8 * u)
                    HStack(spacing: 10 * u) {
                        Text("TIMER")
                        RetroTimer(size: 36 * u)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.timer(.toggle) }
                    .onLongPressGesture { model.timer(.reset) }
                    .accessibilityHint("Tap to start or pause the timer. Touch and hold to reset it.")
                    Spacer(minLength: 8 * u)
                    Text(model.volumeText)
                }
                .font(Retro.lcdFont(36 * u))
                .padding(.horizontal, 26 * u)
                .foregroundStyle(Retro.ink)
                .place(fit.rect(rect))
            }
        case .desk:
            if let rect = screen.lcds["lcd_main"] {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("DESK CLOCK")
                        Spacer()
                        RetroDate()
                    }
                    .font(Retro.lcdFont(36 * u))
                    Spacer(minLength: 0)
                    RetroClock(size: 236 * u).padding(.leading, 22 * u)
                    Spacer(minLength: 0)
                    Line()
                        .stroke(Retro.ink, style: StrokeStyle(lineWidth: max(1, 4 * u), dash: [8 * u, 4 * u]))
                        .frame(height: max(1, 4 * u))
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(playingLabel).font(Retro.lcdFont(32 * u)).lineLimit(1).minimumScaleFactor(0.5)
                            Text(model.songTitle.uppercased()).font(Retro.lcdFont(50 * u)).lineLimit(1)
                        }
                        Spacer(minLength: 12 * u)
                        RetroBars(feed: model.levelFeed, unit: u)
                            .frame(width: 212 * u, height: 66 * u)
                            .padding(.bottom, 8 * u)
                    }
                    .padding(.top, 10 * u)
                }
                .padding(.horizontal, 26 * u)
                .padding(.vertical, 22 * u)
                .foregroundStyle(Retro.ink)
                .place(fit.rect(rect))
            }
            if let rect = screen.lcds["lcd_side"] {
                VStack(alignment: .leading, spacing: 0) {
                    Text("FRONT APP").font(Retro.lcdFont(32 * u))
                    Text(model.frontAppName).font(Retro.lcdFont(50 * u)).lineLimit(1).minimumScaleFactor(0.5)
                    Spacer(minLength: 0)
                    Text("TIMER").font(Retro.lcdFont(32 * u))
                    RetroTimer(size: 56 * u)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24 * u)
                .padding(.vertical, 18 * u)
                .foregroundStyle(Retro.ink)
                .contentShape(Rectangle())
                .onTapGesture { model.timer(.toggle) }
                .onLongPressGesture { model.timer(.reset) }
                .accessibilityHint("Tap to start or pause the timer. Touch and hold to reset it.")
                .place(fit.rect(rect))
            }
            if let rect = screen.lcds["lcd_volume"] {
                Text(model.volumeText)
                    .font(Retro.lcdFont(62 * u))
                    .foregroundStyle(Retro.ink)
                    .place(fit.rect(rect))
            }
        }
    }

    // MARK: Link lamp

    @ViewBuilder
    private func link(_ screen: RetroScreen, _ fit: RetroFit) -> some View {
        if !model.isLinked {
            Image(uiImage: Retro.image("\(kind.rawValue)_led_off"))
                .resizable()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .place(fit.rect(screen.led))
        }
        let rect = fit.rect(screen.linkText)
        Text(model.mode == .demo ? "DEMO" : (model.isLinked ? "MAC LINKED" : "NO LINK"))
            .font(Retro.legendFont(rect.height * 0.62))
            .kerning(rect.height * 0.03)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(Retro.legend)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(model.isLinked ? "Mac linked" : "Mac not linked")
            .allowsHitTesting(false)
            .place(rect)
    }

    // MARK: Pages

    @ViewBuilder
    private func pageControls(_ screen: RetroScreen, _ fit: RetroFit) -> some View {
        if let chips = screen.chips {
            ForEach(Array(chips.enumerated()), id: \.offset) { index, chip in
                let rect = fit.rect(chip)
                let page = deck.chipPage(index)
                Button {
                    if let page { deck.selectPage(page.id) }
                } label: {
                    ZStack {
                        Image(uiImage: Retro.image("\(kind.rawValue)_chip_\(index == 0 ? "accent" : "plain")"))
                            .resizable()
                        Text((page?.title ?? "").uppercased())
                            .font(Retro.legendFont(rect.height * 0.3))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .foregroundStyle(Retro.legend)
                            .padding(.horizontal, rect.width * 0.12)
                            .padding(.bottom, rect.height * 0.08)
                    }
                }
                .buttonStyle(RetroPressStyle(gap: Color(hex: screen.gapColor), size: rect.size, showsGap: false))
                .disabled(page == nil || index == 0)
                .accessibilityLabel(page.map { "\($0.title) page" } ?? "")
                .place(rect)
            }
        }
        if let pageText = screen.pageText {
            let rect = fit.rect(pageText)
            Button(action: deck.nextScreen) {
                Text(deck.pageLabel)
                    .font(Retro.legendFont(rect.height * 0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(Retro.legend)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(deck.screens.count < 2)
            .accessibilityLabel("Next screen")
            .place(rect)
        }
    }
}

enum RetroSpace {
    static let name = "retro.screen"
}

// MARK: - Keys

struct RetroKeys: View {
    @EnvironmentObject private var model: AppModel
    let kind: RetroScreenKind
    let screen: RetroScreen
    let fit: RetroFit
    let deck: DeckContext

    var body: some View {
        let keys = deck.currentKeys
        let gap = Color(hex: screen.gapColor)
        ForEach(Array(screen.keys.enumerated()), id: \.offset) { index, slot in
            // The sprite is a whole grid cell: cap, skirt and shadow.
            let rect = fit.rect(slot.cell)
            if index < keys.count {
                let key = keys[index]
                let art = Retro.capArt(kind, slotTone: slot.tone, emphasis: key.emphasis)
                let state = model.keyState(for: key)
                KeycapButton(art: Retro.image(art), size: rect.size, gap: gap,
                             state: state,
                             // On an orange cap an orange point would not show.
                             activeColour: key.emphasis == .accent ? Retro.cream : Retro.accent,
                             onFire: { model.press(key) },
                             // A hold resets a timer key today. The plan gives the
                             // hold to key editing, which does not exist yet.
                             onLongPress: { model.hold(key) }) {
                    RetroCapLegend(title: key.title, symbol: key.symbol,
                                   colour: Retro.capLegend(art), size: rect.size)
                }
                .accessibilityLabel(key.title)
                .accessibilityValue(state.accessibilityValue)
                // A different key in this position starts with its cap up.
                .id(key.id)
                .place(rect)
            } else if !model.plan.isPro {
                KeycapButton(art: Retro.image(Retro.capArt(kind, slotTone: slot.tone, emphasis: nil)), size: rect.size, gap: gap,
                             onFire: deck.openPro) {
                    RetroCapLegend(title: "Pro", symbol: "lock.fill",
                                   colour: Retro.legend.opacity(0.45), size: rect.size)
                }
                .accessibilityLabel("Key unlocked with Pro")
                .place(rect)
            } else {
                // An unused position keeps a blank cap, as on the device.
                RetroCapFace(art: Retro.capArt(kind, slotTone: slot.tone, emphasis: nil), title: "", symbol: "", colour: .clear, size: rect.size)
                    .background(RoundedRectangle(cornerRadius: rect.width * 0.14).fill(gap))
                    .accessibilityHidden(true)
                    .place(rect)
            }
        }
    }
}

/// A blank keycap photograph with the key's own symbol and name on it.
struct RetroCapFace: View {
    let art: String
    let title: String
    let symbol: String
    let colour: Color
    let size: CGSize

    var body: some View {
        ZStack {
            Image(uiImage: Retro.image(art)).resizable().interpolation(.high)
            RetroCapLegend(title: title, symbol: symbol, colour: colour, size: size)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// The symbol and name printed on a cap's top face.
struct RetroCapLegend: View {
    let title: String
    let symbol: String
    let colour: Color
    let size: CGSize

    var body: some View {
        // Sizes measured on the design render: the symbol is about a
        // quarter of the cap, drawn in outline, and the name sits under it
        // in bold capitals a little over a tenth of the cap.
        VStack(spacing: size.height * 0.065) {
            if !symbol.isEmpty {
                Image(systemName: Self.outline(symbol))
                    .font(.system(size: min(size.width, size.height) * 0.25, weight: .regular))
                    .frame(height: size.height * 0.26)
            }
            if !title.isEmpty {
                Text(title.uppercased())
                    .font(.system(size: min(size.width, size.height) * 0.115, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .foregroundStyle(colour)
        .padding(.horizontal, size.width * 0.1)
        // The photographed cap has its skirt at the bottom; the top face
        // sits a little above the sprite's centre.
        .padding(.bottom, size.height * 0.1)
        .frame(width: size.width, height: size.height)
    }

    /// The render uses outlined symbols. A deck may name a filled one, so
    /// the outlined twin is used where the system has it.
    static func outline(_ symbol: String) -> String {
        guard symbol.hasSuffix(".fill") else { return symbol }
        let plain = String(symbol.dropLast(5))
        return UIImage(systemName: plain) == nil ? symbol : plain
    }
}

/// The press of a small panel button (the page chips): it sinks and
/// darkens within 65 ms and comes back in 110 ms, with the theme's click.
/// It is not scaled. Keys use `KeycapButton`.
struct RetroPressStyle: ButtonStyle {
    let gap: Color
    let size: CGSize
    var showsGap = true

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        ZStack {
            if showsGap {
                RoundedRectangle(cornerRadius: size.width * 0.14)
                    .fill(gap)
                    .padding(-0.5)
            }
            configuration.label
                .offset(y: pressed ? size.height * 0.03 : 0)
                .brightness(pressed ? -0.06 : 0)
                .animation(.easeOut(duration: pressed ? InteractionTiming.pressDown : InteractionTiming.release),
                           value: pressed)
        }
        .contentShape(Rectangle())
        .onChange(of: pressed) { _, isDown in
            FeedbackEngine.shared.play(isDown ? .keyDown : .keyUp)
        }
    }
}

// MARK: - Dial

/// The orange pointer on the photographed knob. Dragging around the knob
/// turns it one hundredth at a time, with a click every other step.
///
/// Only the pointer turns. The knob, its highlights and its shadow are part
/// of the plate and stay put, and the pointer's own shadow is added after
/// the rotation so that it always falls the same way.
struct RetroDialLayer: View {
    let dial: RetroScreen.Dial
    let fit: RetroFit
    @Binding var value: Double

    @State private var tracker = DialTracker()
    @State private var clicks = 0

    var body: some View {
        let center = fit.point(dial.center)
        let radius = fit.length(dial.radius)
        let inner = fit.length(dial.pointerInner), outer = fit.length(dial.pointerOuter)
        let sweep = dial.maxAngle - dial.minAngle
        Capsule()
            .fill(dial.pointerColor.map { AnyShapeStyle(Color(hex: $0)) }
                  ?? AnyShapeStyle(LinearGradient(colors: [Retro.accentLight, Retro.accent],
                                                  startPoint: .leading, endPoint: .trailing)))
            .frame(width: max(2, fit.length(dial.pointerWidth)), height: max(2, outer - inner))
            .offset(y: -(inner + outer) / 2)
            .rotationEffect(.degrees(dial.minAngle + value * sweep))
            .shadow(color: .black.opacity(0.3), radius: 0.6, y: 0.6)
            .frame(width: radius * 2.2, height: radius * 2.2)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(RetroSpace.name))
                    .onChanged { drag in
                        if !tracker.isTurning {
                            tracker.sweep = sweep
                            tracker.begin(value: value)
                        }
                        guard let change = tracker.drag(dx: drag.location.x - center.x, dy: drag.location.y - center.y,
                                                        radius: radius) else { return }
                        value = change.value
                        clicks += abs(change.ticks)
                        let every = max(1, FeedbackEngine.shared.profile.dialTickEvery)
                        if clicks >= every || change.value <= 0 || change.value >= 1 {
                            clicks = 0
                            FeedbackEngine.shared.play(.dialTick)
                        }
                    }
                    .onEnded { _ in tracker.end() }
            )
            .position(center)
            .accessibilityElement()
            .accessibilityLabel("Volume")
            .accessibilityValue("\(Int((value * 100).rounded()))%")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: value = min(1, value + 0.05)
                case .decrement: value = max(0, value - 0.05)
                @unknown default: break
                }
            }
    }
}

// MARK: - Fader

/// A fader in four separate parts: the empty track (in the plate), the
/// lit part of the track, the handle, and the handle's shadow.
///
/// A touch on the handle drags it from where it was grabbed. A touch on the
/// bare track moves the handle there.
struct RetroFaderLayer: View {
    let kind: RetroScreenKind
    let fader: RetroScreen.Fader
    let fit: RetroFit
    @Binding var value: Double
    let label: String

    @State private var tracker = SliderTracker()
    @State private var lastDetent = -1

    var body: some View {
        let track = fit.rect(fader.track)
        let x0 = CGFloat(fader.travel[0]) * fit.size.width, x1 = CGFloat(fader.travel[1]) * fit.size.width
        let knobX = x0 + (x1 - x0) * CGFloat(min(1, max(0, value)))
        let centerY = CGFloat(fader.centerY) * fit.size.height
        let knob = CGSize(width: CGFloat(fader.knob[0]) * fit.size.width, height: CGFloat(fader.knob[1]) * fit.size.height)
        let touch = track.insetBy(dx: -knob.width / 2, dy: -max(0, (44 - track.height) / 2))
        let held = tracker.isDragging
        ZStack {
            Image(uiImage: Retro.image("\(kind.rawValue)_fader_fill"))
                .resizable()
                .allowsHitTesting(false)
                .frame(width: track.width, height: track.height)
                .mask(alignment: .leading) {
                    Rectangle().frame(width: max(0, knobX - track.minX))
                }
                .position(x: track.midX, y: track.midY)
            // The handle's shadow on the panel. It tightens while the
            // handle is held down.
            Ellipse()
                .fill(.black.opacity(held ? 0.2 : 0.3))
                .frame(width: knob.width * 0.86, height: knob.height * 0.8)
                .blur(radius: knob.height * (held ? 0.05 : 0.09))
                .position(x: knobX, y: centerY + knob.height * (held ? 0.05 : 0.1))
                .allowsHitTesting(false)
            Image(uiImage: Retro.image("\(kind.rawValue)_fader_knob"))
                .resizable()
                .allowsHitTesting(false)
                .frame(width: knob.width, height: knob.height)
                .brightness(held ? -0.03 : 0)
                .position(x: knobX, y: centerY)
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named(RetroSpace.name))
                        .onChanged { drag in
                            if !tracker.isDragging {
                                withAnimation(.easeOut(duration: InteractionTiming.pressDown)) {
                                    tracker.begin(touch: drag.location.x, handle: knobX, handleHalfWidth: knob.width / 2)
                                }
                                lastDetent = detent(value)
                            }
                            let next = tracker.value(touch: drag.location.x, start: x0, end: x1)
                            guard next != value else { return }
                            value = next
                            if detent(next) != lastDetent {
                                lastDetent = detent(next)
                                FeedbackEngine.shared.play(.sliderTick)
                            }
                        }
                        .onEnded { _ in
                            withAnimation(.easeOut(duration: InteractionTiming.release)) { tracker.end() }
                        }
                )
                .place(touch)
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((value * 100).rounded()))%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(1, value + 0.05)
            case .decrement: value = max(0, value - 0.05)
            @unknown default: break
            }
        }
    }

    private func detent(_ value: Double) -> Int {
        Int((value * 100).rounded()) / max(1, FeedbackEngine.shared.profile.sliderTickEvery)
    }
}

// MARK: - Meter

/// The needle shows how loud the Mac's audio output is, as measured on
/// the Mac. With no Mac, or with nothing playing, it rests at the left.
struct RetroNeedle: View {
    let meter: RetroScreen.Meter
    let fit: RetroFit
    @ObservedObject var feed: LevelFeed

    var body: some View {
        let length = fit.length(meter.length)
        let shown = min(1, max(0, feed.levels.level))
        Capsule()
            .fill(Retro.legend)
            .frame(width: max(1.5, 5 * fit.unit), height: length)
            .offset(y: -length / 2)
            .rotationEffect(.degrees(meter.minAngle + shown * (meter.maxAngle - meter.minAngle)))
            .animation(.linear(duration: 0.07), value: shown)
            .frame(width: 1, height: 1)
            .position(fit.point(meter.hub))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - LCD pieces

struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

struct RetroClock: View {
    let size: CGFloat

    private static let format: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(Self.format.string(from: context.date))
                .font(Retro.lcdFont(size))
                .lineLimit(1)
                .fixedSize()
        }
    }
}

struct RetroDate: View {
    private static let format: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE dd MMM"
        return formatter
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            Text(Self.format.string(from: context.date).uppercased())
        }
    }
}

struct RetroTimer: View {
    @EnvironmentObject private var model: AppModel
    let size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(ClockFormat.string(seconds: model.timerSeconds(at: context.date)))
                .font(Retro.lcdFont(size))
                .lineLimit(1)
        }
    }
}

/// Level bars on the LCD: the Mac's audio output by frequency band, low
/// notes on the left.
struct RetroBars: View {
    @ObservedObject var feed: LevelFeed
    let unit: CGFloat
    private static let count = SpectrumAnalyzer.defaultBandCount

    var body: some View {
        let bands = feed.levels.bands
        HStack(alignment: .bottom, spacing: 6 * unit) {
            ForEach(0..<Self.count, id: \.self) { i in
                // Spread whatever number of bands arrived across the bars.
                let value = bands.isEmpty ? 0 : bands[min(bands.count - 1, i * bands.count / Self.count)]
                Rectangle().fill(Retro.ink)
                    .scaleEffect(y: max(0.08, CGFloat(value)), anchor: .bottom)
            }
        }
        .animation(.linear(duration: 0.07), value: bands)
        .accessibilityHidden(true)
    }
}
