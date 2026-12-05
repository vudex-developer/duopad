import SwiftUI
import UIKit
import DuoPadKit

/// A blank keycap photograph drawn so that it can sink into its housing.
///
/// The sprite is one picture of a whole key cell: the cap's top face, and
/// below it the cap's front side and its shadow. It is drawn as two layers.
/// The lower strip stays where it is. The face, with the legend on it,
/// slides down over that strip, so the visible side gets shorter, and the
/// housing shows above the cap with its shadow falling on the face. Nothing
/// is scaled and nothing lights up.
struct KeycapSprite<Legend: View>: View {
    let art: UIImage
    let size: CGSize
    /// Colour of the housing under and around the cap.
    let gap: Color
    let shape: InteractionProfile.Keycap
    /// 0 is up, 1 is fully pressed.
    let depth: CGFloat
    @ViewBuilder var legend: () -> Legend

    var body: some View {
        let side = size.height * CGFloat(1 - shape.faceEnd)
        let feather = size.height * 0.03
        let corner = size.width * 0.14
        ZStack {
            // The housing, darker towards the top where the wall shades it.
            RoundedRectangle(cornerRadius: corner).fill(gap)
            LinearGradient(colors: [.black.opacity(shape.wellShadow), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: size.height * 0.14)
                .frame(maxHeight: .infinity, alignment: .top)
                .clipShape(RoundedRectangle(cornerRadius: corner))
            // The cap's front side and contact shadow.
            Image(uiImage: art).resizable().interpolation(.high)
                .mask(alignment: .bottom) {
                    Rectangle().frame(height: side + feather * 2)
                }
            // The top face.
            ZStack {
                Image(uiImage: art).resizable().interpolation(.high)
                legend()
                // The housing wall's shadow on a sunk cap.
                LinearGradient(colors: [.black.opacity(0.16), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: size.height * 0.18)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .opacity(depth)
                    .blendMode(.multiply)
            }
            .brightness(-shape.pressShade * depth)
            .mask {
                VStack(spacing: 0) {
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
    let gap: Color
    var state: KeyFunctionState = .idle
    /// Colour of the small status point while the key's function is on.
    var activeColour: Color = .orange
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
        KeycapSprite(art: art, size: size, gap: gap, shape: feedback.profile.keycap, depth: depth) {
            ZStack {
                legend().opacity(state == .disabled ? 0.35 : 1)
                KeyStatusPoint(state: state, activeColour: activeColour, size: size)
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

/// The small point in the cap's corner that shows what the key's function
/// is doing. It is a painted point, not a lamp: it does not glow.
struct KeyStatusPoint: View {
    let state: KeyFunctionState
    let activeColour: Color
    let size: CGSize
    @State private var dim = false

    var body: some View {
        let diameter = min(size.width, size.height) * 0.075
        Circle()
            .fill(colour ?? .clear)
            .overlay(Circle().strokeBorder(.black.opacity(0.28), lineWidth: max(0.5, diameter * 0.12)))
            .frame(width: diameter, height: diameter)
            .opacity(colour == nil ? 0 : (state == .pending && dim ? 0.3 : 1))
            .position(x: size.width * 0.84, y: size.height * 0.13)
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
        case .idle, .disabled: return nil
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
