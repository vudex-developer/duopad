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
    /// Which side the cover's camera is on when the folded phone is upright.
    var cameraOnTrailing = true
    /// The wordmark opens settings. Say so on the LCD for the first seconds.
    @State private var showTip = !AppModel.storeScreenshots
    @State private var showWidgets = false

    /// The plate's top rows, in `desk_top.png`, cover the top
    /// `deskTopRows` of the plate; `tools/themes/make_desk_spacer.py` makes
    /// them with a strip of empty panel let in below the rim.
    static let deskTopRows: CGFloat = 0.075

    /// Fills the band left above the Desk plate on the folded cover held
    /// upright with more of the panel, instead of black. It is drawn from
    /// the band's top down over the plate's own top rows, so everything
    /// below (the header, the link lamp, the LCDs) keeps its place.
    @ViewBuilder
    private func deskTop(fit: RetroFit, band: CGFloat) -> some View {
        let image = kind == .desk ? Retro.image("desk_top") : UIImage()
        if image.size.width > 0 {
            let height = band + fit.size.height * Self.deskTopRows
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
                .frame(width: fit.size.width, height: height)
                .position(x: fit.size.width / 2, y: height / 2 - band)
        }
    }

    var body: some View {
        GeometryReader { geo in
            if let screen = RetroLayout.screen(kind) {
                let natural = geo.size.width * CGFloat(screen.size[1]) / CGFloat(max(screen.size[0], 1))
                let band = min(topInset, max(0, geo.size.height - natural))
                let fit = RetroFit(screen: screen, in: CGSize(width: geo.size.width, height: geo.size.height - band))
                // The ring round the camera only where that camera is: the
                // iPhone Duo cover held upright (466 pt wide). Other phones
                // keep the small lamp and its words.
                let cameraLamp = band > 0.5 && abs(geo.size.width - Self.duoCoverWidth) < 4
                    && !AppModel.storeScreenshots
                ZStack {
                    Image(uiImage: Retro.image("\(kind.rawValue)_plate"))
                        .resizable()
                        .interpolation(.high)
                        .accessibilityHidden(true)
                    if band > 0.5 {
                        deskTop(fit: fit, band: band)
                    }
                    RetroKeys(kind: kind, screen: screen, fit: fit, deck: deck)
                    LCDLayer(engine: model.widgets, kind: kind, screen: screen, fit: fit, deck: deck,
                             leadingCut: max(0, leadingInset - (geo.size.width - fit.size.width) / 2),
                             showTip: showTip, openWidgets: { showWidgets = true })
                    if let dial = screen.dial {
                        RetroDialLayer(dial: dial, fit: fit, value: model.volumeBinding)
                    }
                    if let fader = screen.vfader {
                        RetroVerticalFaderLayer(kind: kind, fader: fader, fit: fit, value: model.volumeBinding)
                    }
                    ForEach(screen.faders, id: \.id) { fader in
                        RetroFaderLayer(kind: kind, fader: fader, fit: fit,
                                        value: fader.id == "brightness" ? brightness : model.volumeBinding,
                                        label: fader.id == "brightness" ? "Screen brightness" : "Volume")
                    }
                    if let meter = screen.vu {
                        GaugeLayer(engine: model.widgets, meter: meter, fit: fit, deck: deck,
                                   openWidgets: { showWidgets = true })
                    }
                    link(screen, fit, cameraLamp: cameraLamp)
                    if cameraLamp {
                        let inset = (geo.size.width - fit.size.width) / 2
                        let hole = Self.cameraHole(width: geo.size.width, onTrailing: cameraOnTrailing)
                        CameraLamp(lit: model.isLinked, radius: hole.radius)
                            .position(x: hole.center.x - inset, y: hole.center.y - band)
                    }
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
        .sheet(isPresented: $showWidgets) { WidgetSettingsView(engine: model.widgets) }
        .task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            showTip = false
        }
    }

    /// This phone's own screen brightness. It does not touch the Mac's display.
    private var brightness: Binding<Double> {
        Binding(get: { Double(UIScreen.main.brightness) },
                set: { UIScreen.main.brightness = CGFloat($0); model.objectWillChange.send() })
    }

    // MARK: Link lamp

    /// The cover camera's hole on the folded phone held upright, in screen
    /// points: measured on iPhone Duo (466 x 678 pt cover).
    static let duoCoverWidth: CGFloat = 466

    static func cameraHole(width: CGFloat, onTrailing: Bool) -> (center: CGPoint, radius: CGFloat) {
        let fromEdge: CGFloat = 48
        return (CGPoint(x: onTrailing ? width - fromEdge : fromEdge, y: 48), 18.5)
    }

    @ViewBuilder
    private func link(_ screen: RetroScreen, _ fit: RetroFit, cameraLamp: Bool = false) -> some View {
        // With the camera lamp showing the link, the small LED stays dark.
        if !model.isLinked || cameraLamp {
            Image(uiImage: Retro.image("\(kind.rawValue)_led_off"))
                .resizable()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .place(fit.rect(screen.led))
        }
        // On the folded cover held upright the ring round the camera is
        // the link light, and the words would sit just under it.
        if !cameraLamp {
            let rect = fit.rect(screen.linkText)
            Text(model.showsDemoLabels ? "DEMO" : (model.isLinked ? "MAC LINKED" : "NO LINK"))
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
                        // On the chip's face: the sprite is the chip with a
                        // 5 px margin, and the face sits a little above the
                        // middle, over the bevel's lower lip.
                        Text((page?.title ?? "").uppercased())
                            .font(Retro.legendFont(rect.height * 0.22))
                            .kerning(rect.height * 0.01)
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                            .foregroundStyle(Retro.legend)
                            .frame(width: rect.width * 0.7, height: rect.height * 0.4)
                            .offset(y: -rect.height * 0.04)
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
        ForEach(Array(screen.keys.enumerated()), id: \.offset) { index, slot in
            // The sprite is a whole grid cell: cap, skirt and shadow.
            let rect = fit.rect(slot.cell)
            if index < keys.count {
                let key = keys[index]
                let art = Retro.capArt(kind, slotTone: slot.tone, emphasis: key.emphasis)
                let state = model.keyState(for: key)
                let themeID = ThemeStore.shared.active.id
                let spot = KeycapTint.spot(themeID: themeID, artName: art)
                KeycapButton(art: Retro.image(art), size: rect.size,
                             state: state,
                             // The theme's accent where it shows on this cap,
                             // otherwise a lettering colour that does.
                             activeColour: KeycapTint.statusColour(
                                artName: "\(themeID)/\(art)", art: Retro.image(art), spot: spot,
                                candidates: [Retro.accent, Retro.legend, Retro.cream]),
                             spot: spot,
                             topStrip: CapTops.strip(themeID: themeID, screen: kind.rawValue),
                             onFire: { model.press(key) },
                             // A hold resets a timer key today. The plan gives the
                             // hold to key editing, which does not exist yet.
                             onLongPress: { model.hold(key) }) {
                    // A user-defined key past the free limit keeps its place
                    // and name, with a quiet lock in place of its symbol.
                    RetroCapLegend(title: key.title, symbol: key.locked == true ? "lock" : key.symbol,
                                   colour: Retro.capLegend(art).opacity(key.locked == true ? 0.4 : 1),
                                   size: rect.size,
                                   image: key.locked == true ? nil : key.image,
                                   centre: CapFaces.centre(themeID: themeID, artName: art))
                }
                .accessibilityLabel(key.locked == true ? "\(key.title), needs Pro" : key.title)
                .accessibilityValue(state.accessibilityValue)
                // A different key in this position starts with its cap up.
                .id(key.id)
                .place(rect)
            } else {
                // An unused position keeps a blank cap, as on the device.
                // No housing fill behind it: a cap-shaped sprite (Color Pop)
                // would show it as a dark outline around the cap.
                RetroCapFace(art: Retro.capArt(kind, slotTone: slot.tone, emphasis: nil), title: "", symbol: "", colour: .clear, size: rect.size,
                             topStrip: CapTops.strip(themeID: ThemeStore.shared.active.id, screen: kind.rawValue))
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
    var topStrip: CGFloat = 0

    var body: some View {
        ZStack {
            Image(uiImage: Retro.image(art)).resizable().interpolation(.high)
                .mask {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: size.height * topStrip)
                        Rectangle()
                    }
                }
            RetroCapLegend(title: title, symbol: symbol, colour: colour, size: size)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// The strip above the cap in a screen's keycap sprites, as a fraction of
/// the sprite's height: `cap_tops.json` in the theme's folder
/// (tools/themes/trim_cap_tops.py). A sprite cut from a lower row carries
/// the skirt of the cap above there, which on the top row of keys showed as
/// a dark bar. KeycapSprite hides it while the key is up.
@MainActor
enum CapTops {
    private static var tops: [String: [String: Double]] = [:]

    static func strip(themeID: String, screen: String) -> CGFloat {
        if tops[themeID] == nil {
            var decoded: [String: Double] = [:]
            if let url = ThemeStore.folder(for: themeID)?.appendingPathComponent("cap_tops.json"),
               let data = try? Data(contentsOf: url),
               let list = try? JSONDecoder().decode([String: Double].self, from: data) {
                decoded = list
            }
            tops[themeID] = decoded
        }
        return CGFloat(tops[themeID]?[screen] ?? 0)
    }
}

/// Where the top face of each keycap sprite is. Each sprite is cut from a
/// different cell of the render, so its cap is not always in the middle:
/// `cap_faces.json` in the theme's folder (tools/themes/find_cap_faces.py)
/// gives the face as [x0, y0, x1, y1] fractions of the sprite.
@MainActor
enum CapFaces {
    /// A cap whose face is not listed: the old fixed place.
    nonisolated static let standard = CGPoint(x: 0.5, y: 0.45)
    /// The legend sits this much (of the sprite's height) above the face's
    /// middle, which reads as centred on a cap seen slightly from above.
    static let lift = 0.015
    private static var faces: [String: [String: [Double]]] = [:]

    static func centre(themeID: String, artName: String) -> CGPoint {
        if faces[themeID] == nil {
            var decoded: [String: [Double]] = [:]
            if let url = ThemeStore.folder(for: themeID)?.appendingPathComponent("cap_faces.json"),
               let data = try? Data(contentsOf: url),
               let list = try? JSONDecoder().decode([String: [Double]].self, from: data) {
                decoded = list
            }
            faces[themeID] = decoded
        }
        guard let f = faces[themeID]?[artName], f.count == 4 else { return standard }
        return CGPoint(x: (f[0] + f[2]) / 2, y: (f[1] + f[3]) / 2 - lift)
    }
}

/// The symbol and name printed on a cap's top face.
struct RetroCapLegend: View {
    let title: String
    let symbol: String
    let colour: Color
    let size: CGSize
    /// A picture from the Mac (PadKey.image) drawn in place of the symbol.
    var image: String? = nil
    /// The middle of the cap's top face, as fractions of the sprite.
    var centre = CapFaces.standard
    @ObservedObject private var pictures = KeyImageStore.shared

    var body: some View {
        let side = min(size.width, size.height)
        if let picture = pictures.image(image) {
            // An app or website icon fills most of the top face, the way
            // icon keys do on stream decks, with the name small under it.
            VStack(spacing: side * 0.025) {
                Image(uiImage: picture)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: side * 0.5, height: side * 0.5)
                    .clipShape(RoundedRectangle(cornerRadius: side * 0.5 * 0.22, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: side * 0.012, y: side * 0.008)
                if !title.isEmpty {
                    Text(title.uppercased())
                        .font(.system(size: side * 0.08, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .foregroundStyle(colour)
            .frame(width: size.width * 0.8)
            .frame(width: size.width, height: size.height)
            .offset(x: (centre.x - 0.5) * size.width, y: (centre.y - 0.5) * size.height)
        } else {
            symbolLegend
        }
    }

    private var symbolLegend: some View {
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
        .frame(width: size.width * 0.8)
        .frame(width: size.width, height: size.height)
        // On the middle of the cap's top face, which is not always the
        // middle of the sprite (see CapFaces).
        .offset(x: (centre.x - 0.5) * size.width, y: (centre.y - 0.5) * size.height)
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

// MARK: - Vertical fader

/// The upright volume fader of Dark Soft Touch. The panel and the empty
/// groove are in the plate. On top: the 0 to 100 scale, the cyan level
/// up to the handle, the handle's shadow and the handle itself.
///
/// Dragging up turns the volume up. A touch on the handle drags it from
/// where it was grabbed; a touch elsewhere on the groove moves it there.
struct RetroVerticalFaderLayer: View {
    let kind: RetroScreenKind
    let fader: RetroScreen.VerticalFader
    let fit: RetroFit
    @Binding var value: Double

    @State private var tracker = SliderTracker()
    @State private var lastDetent = -1

    static let cyan = Color(red: 0.13, green: 0.82, blue: 0.97)
    static let cyanDeep = Color(red: 0.02, green: 0.62, blue: 0.86)

    var body: some View {
        let W = fit.size.width, H = fit.size.height
        let slot = fit.rect(fader.slot)
        let x = CGFloat(fader.x) * W
        let y0 = CGFloat(fader.travel[0]) * H, y1 = CGFloat(fader.travel[1]) * H
        let v = CGFloat(min(1, max(0, value)))
        let knobY = y0 + (y1 - y0) * v
        let knob = CGSize(width: CGFloat(fader.knob[0]) * W, height: CGFloat(fader.knob[1]) * H)
        let levelW = CGFloat(fader.levelWidth) * W
        // The level starts at the 0 mark, not at the groove's far end.
        let levelBottom = min(slot.maxY - levelW * 0.15, y0 + levelW * 0.5)
        let knobMid = knobY + (0.5 - CGFloat(fader.knobAnchor ?? 0.5)) * knob.height
        let held = tracker.isDragging
        ZStack {
            scale(W: W, H: H, y0: y0, y1: y1)
            if value > 0.004 {
                Capsule()
                    .fill(LinearGradient(colors: [Self.cyanDeep, Self.cyan, Self.cyan, Self.cyanDeep],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: levelW, height: max(levelW, levelBottom - knobY))
                    .shadow(color: Self.cyan.opacity(0.45), radius: levelW * 0.35)
                    .position(x: x, y: (levelBottom + min(knobY, levelBottom - levelW)) / 2)
                    .allowsHitTesting(false)
            }
            // The handle's shadow on the panel, tighter while held down.
            RoundedRectangle(cornerRadius: knob.height * 0.15)
                .fill(.black.opacity(held ? 0.3 : 0.4))
                .frame(width: knob.width * 0.92, height: knob.height * 0.8)
                .blur(radius: knob.height * (held ? 0.05 : 0.1))
                .position(x: x, y: knobMid + knob.height * (held ? 0.08 : 0.16))
                .allowsHitTesting(false)
            Image(uiImage: Retro.image("\(kind.rawValue)_vfader_knob"))
                .resizable()
                .interpolation(.high)
                .allowsHitTesting(false)
                .frame(width: knob.width, height: knob.height)
                .brightness(held ? -0.03 : 0)
                .position(x: x, y: knobMid)
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named(RetroSpace.name))
                        .onChanged { drag in
                            if !tracker.isDragging {
                                withAnimation(.easeOut(duration: InteractionTiming.pressDown)) {
                                    tracker.begin(touch: drag.location.y, handle: knobY, handleHalfWidth: knob.height / 2)
                                }
                                lastDetent = detent(value)
                            }
                            let next = tracker.value(touch: drag.location.y, start: y0, end: y1)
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
                .place(CGRect(x: x - max(knob.width, 44) / 2, y: min(y0, y1) - knob.height / 2,
                              width: max(knob.width, 44), height: abs(y0 - y1) + knob.height))
        }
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

    /// Ticks every 5%, longer and brighter every 10%, numbered 0 to 100.
    private func scale(W: CGFloat, H: CGFloat, y0: CGFloat, y1: CGFloat) -> some View {
        let mainX = (CGFloat(fader.mainTicks[0]) * W, CGFloat(fader.mainTicks[1]) * W)
        let minorX = (CGFloat(fader.minorTicks[0]) * W, CGFloat(fader.minorTicks[1]) * W)
        let labelSize = CGFloat(fader.labelHeight) * H
        let line = max(1, labelSize * 0.16)
        return ZStack {
            Canvas { context, _ in
                for step in 0...20 {
                    let y = y0 + (y1 - y0) * CGFloat(step) / 20
                    let main = step % 2 == 0
                    let (a, b) = main ? mainX : minorX
                    let rect = CGRect(x: a, y: y - line / 2, width: b - a, height: line)
                    context.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: line * 0.6), cornerRadius: line / 2),
                                 with: .color(.black.opacity(0.6)))
                    context.fill(Path(roundedRect: rect, cornerRadius: line / 2),
                                 with: .linearGradient(Gradient(colors: [.white.opacity(main ? 0.55 : 0.22),
                                                                         .white.opacity(main ? 0.85 : 0.32),
                                                                         .white.opacity(main ? 0.55 : 0.22)]),
                                                       startPoint: CGPoint(x: a, y: y), endPoint: CGPoint(x: b, y: y)))
                }
            }
            ForEach(0...10, id: \.self) { step in
                Text("\(step * 10)")
                    .font(.system(size: labelSize, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                    .shadow(color: .black.opacity(0.8), radius: 0.5, y: labelSize * 0.06)
                    .fixedSize()
                    .position(x: CGFloat(fader.labelX) * W, y: y0 + (y1 - y0) * CGFloat(step) / 10)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
        let length = meter.needleLength(fit)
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

/// A lamp ring round the cover camera: a metal bezel with a lens ring that
/// is lit green while the Mac is linked. No bloom, as in every theme; the
/// lit lens only gets a highlight on its upper edge.
struct CameraLamp: View {
    let lit: Bool
    let radius: CGFloat

    var body: some View {
        let lens = radius + 4
        let bezel = lens + 3
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.78), Color(white: 0.32)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: bezel * 2, height: bezel * 2)
                .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
            Circle()
                .fill(lit ? Color(red: 0.30, green: 0.86, blue: 0.42) : Color(red: 0.16, green: 0.22, blue: 0.17))
                .overlay(
                    Circle().strokeBorder(
                        LinearGradient(colors: [.white.opacity(lit ? 0.7 : 0.25), .clear],
                                       startPoint: .top, endPoint: .center),
                        lineWidth: 1.5))
                .frame(width: lens * 2, height: lens * 2)
            // The hole itself stays black; the camera is in it.
            Circle()
                .fill(Color.black)
                .frame(width: radius * 2, height: radius * 2)
        }
        .animation(.easeInOut(duration: 0.2), value: lit)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(lit ? "Mac linked" : "Mac not linked")
    }
}
