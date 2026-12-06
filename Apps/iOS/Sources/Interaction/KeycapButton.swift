import SwiftUI
import UIKit
import DuoPadKit

/// A blank keycap photograph drawn so that it can sink into its housing.
///
/// The sprite is one picture of a key cell: the cap's top face, and below
/// it the cap's front side and its shadow. It is drawn twice. One copy
/// stays where it is. The other, cut to the top face and carrying the
/// legend, slides down over it, so the visible side gets shorter and the
/// housing's shadow falls on the face. Nothing is scaled and nothing lights
/// up. A sprite may fill its whole cell or have a clear margin around the cap.
/// The shadow over the band a pressed cap uncovers. Retro's cap rim is lit
/// cream on a warm housing, so it needs a strong warm shade; on Minimal a
/// light grey one is enough (a dark one reads as a bar).
struct WallShade {
    var colour: Color
    var top: Double
    var bottom: Double
    var fade: CGFloat

    @MainActor static var current: WallShade {
        switch ThemeStore.shared.active.id {
        case "retro-original":
            return WallShade(colour: Color(red: 0.33, green: 0.24, blue: 0.15), top: 0.55, bottom: 0.6, fade: 0.14)
        default:
            return WallShade(colour: .black, top: 0.05, bottom: 0.32, fade: 0.12)
        }
    }
}

struct KeycapSprite<Legend: View>: View {
    let art: UIImage
    let size: CGSize
    let shape: InteractionProfile.Keycap
    /// 0 is up, 1 is fully pressed.
    let depth: CGFloat
    /// Height of the strip above the cap, as a fraction of the sprite (see
    /// CapTops). Hidden while the key is up, so the plate shows there.
    var topStrip: CGFloat = 0
    @ViewBuilder var legend: () -> Legend

    var body: some View {
        let side = size.height * CGFloat(1 - shape.faceEnd)
        let feather = size.height * 0.03
        ZStack {
            // The cap as it stands at rest. The face slides down over it,
            // which leaves two parts of it in view: at the bottom the
            // cap's front side and contact shadow, now shorter, and at the
            // top the first rows of the picture. Those rows are the rim of
            // the housing around the cap, so the housing seems to rise
            // above the sunk cap in the housing's own colour and with the
            // cap's own rounded outline. A flat fill here showed as a
            // square-cornered strip on themes with a light plate.
            Image(uiImage: art).resizable().interpolation(.high)
                // A sprite cut from a lower row carries the skirt of the
                // cap above in this strip. At rest the plate shows there
                // instead; pressed, the strip is the housing's rim.
                // That strip stays hidden when pressed too: cut on a square
                // cell, it showed as a dark bar with square ends.
                .mask {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: size.height * topStrip)
                        Rectangle()
                    }
                }
            if topStrip > 0 {
                // What the sunk face uncovers at its top edge: the housing
                // wall in shadow, faded out towards the sides so no square
                // end shows.
                let band = depth * CGFloat(shape.travel) * size.height
                let wall = WallShade.current
                LinearGradient(colors: [wall.colour.opacity(wall.top * depth), wall.colour.opacity(wall.bottom * depth)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: size.width, height: band + feather)
                    .mask {
                        LinearGradient(stops: [.init(color: .clear, location: 0.0),
                                               .init(color: .black, location: wall.fade),
                                               .init(color: .black, location: 1 - wall.fade),
                                               .init(color: .clear, location: 1.0)],
                                       startPoint: .leading, endPoint: .trailing)
                    }
                    .blur(radius: 1.2)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .offset(y: size.height * topStrip)
            }
            // The top face.
            ZStack {
                Image(uiImage: art).resizable().interpolation(.high)
                legend()
                // The shade of a sunk cap and the housing wall's shadow on
                // it. Both are cut to the cap's outline: a sprite can have a
                // clear margin, and darkening that margin (which brightness
                // on the whole layer did) tints the cell as a grey rectangle.
                ZStack {
                    Color.black.opacity(shape.pressShade * 1.6)
                    LinearGradient(colors: [.black.opacity(shape.wellShadow * 0.35), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: size.height * 0.18)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                .opacity(depth)
                .mask { Image(uiImage: art).resizable().interpolation(.high) }
            }
            .mask {
                VStack(spacing: 0) {
                    Color.clear.frame(height: size.height * topStrip)
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: feather)
                    Color.clear.frame(height: side)
                }
            }
            .offset(y: depth * CGFloat(shape.travel) * size.height)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

/// A key: the sinking cap, the touch rules and the function state.
///
/// The cap follows the finger. The command runs on release while the
/// finger is still on the key; sliding off cancels. See `KeyTouchMachine`.
struct KeycapButton<Legend: View>: View {
    let art: UIImage
    let size: CGSize
    var state: KeyFunctionState = .idle
    /// Colour of the small status point while the key's function is on.
    var activeColour: Color = .orange
    /// Where the status point goes on this cap.
    var spot = KeycapSpot.standard
    /// The strip above the cap in the sprite (CapTops).
    var topStrip: CGFloat = 0
    let onFire: () -> Void
    var onLongPress: (() -> Void)?
    @ViewBuilder var legend: () -> Legend

    @State private var machine = KeyTouchMachine()
    @State private var depth: CGFloat = 0
    @State private var downAt = 0.0
    @State private var pressCount = 0
    @GestureState private var touching = false

    private var feedback: FeedbackEngine { .shared }

    var body: some View {
        KeycapSprite(art: art, size: size, shape: feedback.profile.keycap, depth: depth, topStrip: topStrip) {
            ZStack {
                legend().opacity(state == .disabled ? 0.35 : 1)
                KeyStatusPoint(state: state, activeColour: activeColour, spot: spot, size: size)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($touching) { _, isTouching, _ in isTouching = true }
                .onChanged { drag in
                    if machine.isTouching {
                        run(machine.move(inside: reach.contains(drag.location)))
                    } else {
                        begin()
                    }
                }
                .onEnded { drag in
                    run(machine.up(inside: reach.contains(drag.location), at: CACurrentMediaTime(),
                                   canFire: state.acceptsCommands))
                }
        )
        .onChange(of: touching) { _, isTouching in
            // The gesture state drops back without `onEnded` when the
            // system takes the touch away. Wait one turn so that a normal
            // release is handled first.
            guard !isTouching else { return }
            Task { @MainActor in
                if machine.isTouching { run(machine.cancel()) }
            }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if state.acceptsCommands { onFire() } }
    }

    /// A finger may drift a little past the cap's edge and still count.
    private var reach: CGRect {
        CGRect(origin: .zero, size: size).insetBy(dx: -size.width * 0.15, dy: -size.height * 0.15)
    }

    private func begin() {
        machine.longPressAfter = onLongPress == nil ? .infinity : InteractionTiming.longPress
        let effects = machine.down(at: CACurrentMediaTime(), enabled: state != .disabled)
        guard !effects.isEmpty else { return }
        run(effects)
        pressCount += 1
        let press = pressCount
        guard onLongPress != nil else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(InteractionTiming.longPress * 1_000_000_000))
            guard press == pressCount else { return }
            run(machine.poll(at: CACurrentMediaTime()))
        }
    }

    private func run(_ effects: [KeyTouchMachine.Effect]) {
        for effect in effects {
            switch effect {
            case .pressDown:
                downAt = CACurrentMediaTime()
                feedback.play(.keyDown)
                withAnimation(.easeOut(duration: InteractionTiming.pressDown)) { depth = 1 }
            case .pressUp:
                // A quick tap still shows the cap at the bottom for a moment.
                let wait = max(0, InteractionTiming.minimumPressVisible - (CACurrentMediaTime() - downAt))
                feedback.play(.keyUp)
                withAnimation(.easeOut(duration: InteractionTiming.release).delay(wait)) { depth = 0 }
            case .fire:
                onFire()
            case .longPress:
                feedback.play(.longPress)
                onLongPress?()
            case .cancelled:
                break
            }
        }
    }
}

/// Where the status point sits on a cap, as fractions of the key cell.
struct KeycapSpot: Equatable {
    var x: Double
    var y: Double
    /// Fraction of the cell's width.
    var diameter: Double
    /// The cap's picture already has a point printed here. The live point
    /// is drawn over it, so the cap never shows two.
    var isPrinted = false

    /// For caps with no printed point: inside the top face, clear of the
    /// rounded corner on every theme's cap.
    static let standard = KeycapSpot(x: 0.76, y: 0.21, diameter: 0.07)
}

/// The small point in the cap's corner that shows what the key's function
/// is doing. It is a painted point, not a lamp: it does not glow.
struct KeyStatusPoint: View {
    let state: KeyFunctionState
    let activeColour: Color
    var spot = KeycapSpot.standard
    let size: CGSize
    @State private var dim = false

    var body: some View {
        // A little larger than a printed point, to cover its soft edge.
        let diameter = size.width * min(0.12, spot.diameter * (spot.isPrinted ? 1.15 : 1))
        Circle()
            .fill(colour ?? .clear)
            .overlay(Circle().strokeBorder(.black.opacity(0.28), lineWidth: max(0.5, diameter * 0.12)))
            .frame(width: diameter, height: diameter)
            .opacity(colour == nil ? 0 : (state == .pending && dim ? 0.3 : 1))
            .position(x: size.width * spot.x, y: size.height * spot.y)
            .animation(.easeInOut(duration: InteractionTiming.toggle), value: state)
            .onChange(of: state, initial: true) { _, now in
                dim = false
                guard now == .pending else { return }
                withAnimation(.easeInOut(duration: 0.35).repeatForever(autoreverses: true)) { dim = true }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var colour: Color? {
        switch state {
        // A printed point looks switched on in the render. While the
        // function is off it is covered with a dark, unlit one.
        case .idle, .disabled: return spot.isPrinted ? Color(hex: "#3B3733") : nil
        case .active: return activeColour
        case .pending: return Color(hex: "#E8B33A")
        case .success: return Color(hex: "#4FA65B")
        case .error: return Color(hex: "#D23B2E")
        }
    }
}

extension KeyFunctionState {
    /// Spoken after the key's name.
    var accessibilityValue: String {
        switch self {
        case .idle: return ""
        case .active: return "On"
        case .pending: return "Working"
        case .success: return "Done"
        case .disabled: return "Unavailable"
        case .error: return "Failed"
        }
    }
}

/// Picks the status point's colour for a cap from the cap's own picture, so
/// that the point shows on any theme's cap: pink on a pink cap would not.
@MainActor
enum KeycapTint {
    private static var cache: [String: Color] = [:]
    private static var printed: [String: [String: [Double]]] = [:]

    /// Where the status point goes on a cap sprite of a theme: over the
    /// point printed on the sprite if `cap_points.json` in the theme's
    /// folder lists one (tools/interaction/find_cap_points.py writes it),
    /// otherwise the standard place.
    static func spot(themeID: String, artName: String) -> KeycapSpot {
        if printed[themeID] == nil {
            var points: [String: [Double]] = [:]
            if let url = ThemeStore.folder(for: themeID)?.appendingPathComponent("cap_points.json"),
               let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode([String: [Double]].self, from: data) {
                points = decoded
            }
            printed[themeID] = points
        }
        guard let p = printed[themeID]?[artName], p.count == 3 else { return .standard }
        return KeycapSpot(x: p[0], y: p[1], diameter: p[2], isPrinted: true)
    }

    /// The first of `candidates` that stands out from the cap where the
    /// point is drawn and from the face around it. If none clearly does,
    /// the one that stands out most. Put the preferred colour first.
    static func statusColour(artName: String, art: UIImage, spot: KeycapSpot = .standard, candidates: [Color]) -> Color {
        guard let first = candidates.first else { return .orange }
        let key = artName + "|" + candidates.map { $0.description }.joined(separator: ",")
        if let known = cache[key] { return known }
        // The open face beside the point. The point itself is drawn over
        // whatever is printed under it, so only the face matters.
        guard let face = sample(art, x: max(0.1, spot.x - 0.2), y: min(0.9, spot.y + 0.14)) else { return first }
        var best = first, bestScore = -1.0
        var chosen: Color?
        for candidate in candidates {
            guard let rgb = components(candidate) else { continue }
            let score = distance(rgb, face)
            if chosen == nil, score >= 0.4 { chosen = candidate }
            if score > bestScore {
                best = candidate
                bestScore = score
            }
        }
        let result = chosen ?? best
        cache[key] = result
        return result
    }

    private static func distance(_ a: [Double], _ b: [Double]) -> Double {
        zip(a, b).map { ($0 - $1) * ($0 - $1) }.reduce(0, +).squareRoot()
    }

    private static func components(_ colour: Color) -> [Double]? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(colour).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        return [Double(r), Double(g), Double(b)]
    }

    /// The average colour of a small patch of the image, centred on a
    /// point given as fractions of its size.
    private static func sample(_ image: UIImage, x: CGFloat, y: CGFloat) -> [Double]? {
        guard let source = image.cgImage else { return nil }
        let w = CGFloat(source.width), h = CGFloat(source.height)
        let side = max(2, min(w, h) * 0.05)
        let patch = CGRect(x: x * w - side / 2, y: y * h - side / 2, width: side, height: side)
        guard let cut = source.cropping(to: patch) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cut, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let alpha = Double(pixel[3]) / 255
        guard alpha > 0.1 else { return nil }
        return (0..<3).map { Double(pixel[$0]) / 255 / alpha }
    }
}
