import SwiftUI
import UIKit
import DuoPadKit

/// Colours and fonts for the Retro Console theme. Everything is drawn in
/// code so labels, the clock and control positions stay live, and so the
/// same components scale to any screen. Further themes swap this palette.
enum Retro {
    static let body = Color(hex: "#EFE5D4")
    static let bodyShade = Color(hex: "#E2D6C1")
    static let well = Color(hex: "#D6C9B3")
    static let key = Color(hex: "#F3EADB")
    static let keySkirt = Color(hex: "#CFC2AB")
    static let accent = Color(hex: "#EE5A20")
    static let accentSkirt = Color(hex: "#B53F10")
    static let olive = Color(hex: "#6F7A3C")
    static let oliveSkirt = Color(hex: "#4C5527")
    static let lcd = Color(hex: "#AEBB80")
    static let ink = Color(hex: "#1C2614")
    static let legend = Color(hex: "#1B1A17")
    static let metal = Color(hex: "#D9D3C7")

    static func lcdFont(_ size: CGFloat) -> Font {
        // VT323 is bundled (SIL Open Font License). Falls back to the system
        // monospaced face for glyphs it lacks, such as Korean.
        .custom("VT323-Regular", size: size)
    }

    static func legendFont(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy, design: .rounded)
    }
}

// MARK: - Panel pieces

struct RetroPanel: View {
    var body: some View {
        LinearGradient(colors: [Retro.body, Retro.bodyShade], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

/// The recessed tray the keys sit in.
struct RetroWell<Content: View>: View {
    var radius: CGFloat = 22
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(8)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Retro.well)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(colors: [.black.opacity(0.28), .white.opacity(0.55)],
                                               startPoint: .top, endPoint: .bottom),
                                lineWidth: 2)
                    }
            }
    }
}

struct RetroLCD<Content: View>: View {
    var radius: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .foregroundStyle(Retro.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                ZStack {
                    Retro.lcd
                    // Pixel grid.
                    Canvas { context, size in
                        var path = Path()
                        let step: CGFloat = 3
                        var x: CGFloat = 0
                        while x < size.width { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)); x += step }
                        var y: CGFloat = 0
                        while y < size.height { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)); y += step }
                        context.stroke(path, with: .color(.black.opacity(0.05)), lineWidth: 0.5)
                    }
                    LinearGradient(colors: [.black.opacity(0.18), .clear], startPoint: .top, endPoint: .center)
                        .blendMode(.multiply)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.black.opacity(0.35), lineWidth: 1.5)
            }
            .padding(5)
            .background {
                RoundedRectangle(cornerRadius: radius + 5, style: .continuous)
                    .fill(Retro.key)
                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
            }
    }
}

struct RetroLED: View {
    let on: Bool
    let label: String

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(on ? Retro.accent : Color.gray.opacity(0.45))
                .frame(width: 10, height: 10)
                .shadow(color: on ? Retro.accent.opacity(0.9) : .clear, radius: 5)
                .overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5))
            Text(label)
                .font(Retro.lcdFont(17))
                .foregroundStyle(Retro.legend)
                .lineLimit(1)
        }
    }
}

// MARK: - Keycap

enum RetroCapKind {
    case plain, accent, go, locked

    init(_ emphasis: KeyEmphasis?) {
        switch emphasis {
        case .accent: self = .accent
        case .go: self = .go
        case nil: self = .plain
        }
    }

    var top: Color {
        switch self {
        case .plain, .locked: return Retro.key
        case .accent: return Retro.accent
        case .go: return Retro.olive
        }
    }

    var skirt: Color {
        switch self {
        case .plain, .locked: return Retro.keySkirt
        case .accent: return Retro.accentSkirt
        case .go: return Retro.oliveSkirt
        }
    }

    var legend: Color {
        switch self {
        case .plain, .accent: return Retro.legend
        case .locked: return Retro.legend.opacity(0.35)
        case .go: return .white
        }
    }
}

/// A keycap that travels down when pressed.
struct RetroCapStyle: ButtonStyle {
    var kind: RetroCapKind = .plain
    var radius: CGFloat = 14

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let travel: CGFloat = pressed ? 3 : 0
        return ZStack {
            // Skirt: the side of the cap you see below its top face.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(kind.skirt)
                .shadow(color: .black.opacity(pressed ? 0.15 : 0.32), radius: pressed ? 1.5 : 4, y: pressed ? 1 : 4)
            // Top face.
            RoundedRectangle(cornerRadius: radius - 1, style: .continuous)
                .fill(LinearGradient(colors: [kind.top.opacity(0.92), kind.top],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: radius - 1, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.05)],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 1.5)
                }
                .padding(.bottom, 5 - travel)
                .padding(.top, travel)
            configuration.label
                .foregroundStyle(kind.legend)
                .padding(.bottom, 5 - travel)
                .padding(.top, travel)
                .padding(.horizontal, 4)
        }
        .brightness(pressed ? -0.04 : 0)
        .animation(.easeOut(duration: 0.06), value: pressed)
    }
}

struct RetroKeyCap: View {
    let title: String
    let symbol: String
    var kind: RetroCapKind = .plain
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                VStack(spacing: side * 0.07) {
                    Image(systemName: symbol)
                        .font(.system(size: side * 0.27, weight: .semibold))
                    Text(title.uppercased())
                        .font(Retro.legendFont(max(9, side * 0.15)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .buttonStyle(RetroCapStyle(kind: kind))
        .accessibilityLabel(title)
    }
}

/// A small text-only cap for page selection.
struct RetroChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title.uppercased())
                .font(Retro.legendFont(13))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 12)
                .frame(minWidth: 58, maxHeight: .infinity)
        }
        .buttonStyle(RetroCapStyle(kind: selected ? .accent : .plain, radius: 10))
        .frame(height: 40)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Dial and fader

/// A knob that turns through 270 degrees. Dragging around it changes the
/// value, with a light haptic tick every five percent.
struct RetroDial: View {
    @Binding var value: Double
    var label = "음량"

    @State private var lastAngle: Double?
    @State private var lastTick = -1

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                // Shadowed seat.
                Circle().fill(Retro.well)
                    .overlay(Circle().strokeBorder(.black.opacity(0.2), lineWidth: 1))
                // Knurled ring.
                Circle()
                    .strokeBorder(style: StrokeStyle(lineWidth: side * 0.05, dash: [1.5, 2]))
                    .foregroundStyle(.black.opacity(0.4))
                    .padding(side * 0.05)
                // Brushed metal top.
                Circle()
                    .fill(AngularGradient(colors: [Retro.metal, .white, Retro.metal, Color(hex: "#B9B2A4"),
                                                   Retro.metal, .white, Retro.metal, Color(hex: "#B9B2A4"), Retro.metal],
                                          center: .center))
                    .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1))
                    .padding(side * 0.11)
                    .shadow(color: .black.opacity(0.35), radius: 5, y: 4)
                // Pointer.
                Capsule()
                    .fill(Retro.accent)
                    .frame(width: side * 0.035, height: side * 0.17)
                    .offset(y: -side * 0.24)
                    .rotationEffect(.degrees(-135 + value * 270))
            }
            .frame(width: side, height: side)
            .position(center)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let angle = atan2(drag.location.y - center.y, drag.location.x - center.x) * 180 / .pi
                        defer { lastAngle = angle }
                        guard let previous = lastAngle else { return }
                        var delta = angle - previous
                        if delta > 180 { delta -= 360 }
                        if delta < -180 { delta += 360 }
                        value = min(1, max(0, value + delta / 270))
                        let tick = Int((value * 20).rounded())
                        if tick != lastTick {
                            lastTick = tick
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                    }
                    .onEnded { _ in lastAngle = nil }
            )
        }
        .aspectRatio(1, contentMode: .fit)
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
}

struct RetroFader: View {
    let title: String
    @Binding var value: Double

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(Retro.lcdFont(18))
                .foregroundStyle(Retro.legend)
                .fixedSize()
            GeometryReader { geo in
                let knob: CGFloat = 24
                let travel = max(1, geo.size.width - knob)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: "#3A352C"))
                        .overlay(Capsule().strokeBorder(.black.opacity(0.4), lineWidth: 1))
                        .frame(height: 10)
                    Capsule().fill(LinearGradient(colors: [Retro.accent.opacity(0.85), Retro.accent],
                                                  startPoint: .top, endPoint: .bottom))
                        .frame(width: knob / 2 + travel * value, height: 8)
                        .padding(.leading, 1)
                    Circle()
                        .fill(RadialGradient(colors: [Color(hex: "#FF8A4F"), Retro.accent],
                                             center: .topLeading, startRadius: 1, endRadius: knob))
                        .overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 2)
                        .frame(width: knob, height: knob)
                        .offset(x: travel * value)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    value = min(1, max(0, (drag.location.x - knob / 2) / travel))
                })
            }
            .frame(height: 32)
        }
        .accessibilityElement()
        .accessibilityLabel(title)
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

// MARK: - Meter

/// Decorative needle meter. It sways while music plays. It does not measure
/// the real audio level, which the Mac does not report.
struct RetroVUMeter: View {
    let active: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let level = active ? 0.55 + 0.25 * sin(t * 5.1) + 0.12 * sin(t * 12.7) : 0.08
            Canvas { ctx, size in
                let pivot = CGPoint(x: size.width / 2, y: size.height * 0.92)
                let radius = min(size.width * 0.44, size.height * 0.78)
                func point(_ fraction: Double, _ r: CGFloat) -> CGPoint {
                    let angle = (-150 + 120 * fraction) * .pi / 180
                    return CGPoint(x: pivot.x + cos(angle) * r, y: pivot.y + sin(angle) * r)
                }
                var arc = Path()
                arc.addArc(center: pivot, radius: radius, startAngle: .degrees(-150), endAngle: .degrees(-30), clockwise: false)
                ctx.stroke(arc, with: .color(Retro.legend), lineWidth: 1.5)
                var hot = Path()
                hot.addArc(center: pivot, radius: radius - 4, startAngle: .degrees(-60), endAngle: .degrees(-30), clockwise: false)
                ctx.stroke(hot, with: .color(Retro.accent), lineWidth: 5)
                for i in 0...6 {
                    var tick = Path()
                    tick.move(to: point(Double(i) / 6, radius))
                    tick.addLine(to: point(Double(i) / 6, radius + 6))
                    ctx.stroke(tick, with: .color(Retro.legend), lineWidth: 1)
                }
                var needle = Path()
                needle.move(to: pivot)
                needle.addLine(to: point(min(1, max(0, level)), radius - 2))
                ctx.stroke(needle, with: .color(Retro.legend), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: pivot.x - 5, y: pivot.y - 5, width: 10, height: 10)), with: .color(Retro.legend))
            }
        }
        .padding(8)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: [.white, Color(hex: "#F1ECE2")], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.black.opacity(0.2), lineWidth: 1))
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Retro.key)
            .shadow(color: .black.opacity(0.18), radius: 2, y: 1))
        .accessibilityHidden(true)
    }
}

/// Level bars for the LCD. Decorative, like the needle meter.
struct RetroBars: View {
    let active: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 8, paused: !active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<12, id: \.self) { i in
                    let h = active ? 0.3 + 0.7 * abs(sin(t * 3 + Double(i) * 1.7)) : 0.12
                    Rectangle().fill(Retro.ink).frame(width: 5).scaleEffect(y: h, anchor: .bottom)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
