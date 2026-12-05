import Foundation

/// How one theme's controls move, sound and feel. A theme names a profile
/// through its sound pack. Nothing here adds light: a pressed key is shown
/// by the cap sinking and its shading, in every theme.
public struct InteractionProfile: Codable, Equatable, Sendable {
    public struct Keycap: Codable, Equatable, Sendable {
        /// How far the cap sinks, as a part of the key cell's height.
        public var travel: Double
        /// Where the cap's top face ends and its front side begins, as a
        /// part of the cell's height from the top.
        public var faceEnd: Double
        /// How much darker the face gets at the bottom of its travel.
        public var pressShade: Double
        /// Strength of the shadow the housing throws on a sunk cap.
        public var wellShadow: Double

        public init(travel: Double, faceEnd: Double, pressShade: Double, wellShadow: Double) {
            self.travel = travel
            self.faceEnd = faceEnd
            self.pressShade = pressShade
            self.wellShadow = wellShadow
        }
    }

    public struct Tap: Codable, Equatable, Sendable {
        public var intensity: Double
        public var sharpness: Double
        public init(_ intensity: Double, _ sharpness: Double) {
            self.intensity = intensity
            self.sharpness = sharpness
        }
    }

    public struct Sounds: Codable, Equatable, Sendable {
        public var keyDown: ClickSpec
        public var keyUp: ClickSpec
        public var dialTick: ClickSpec
        public var sliderTick: ClickSpec
    }

    public struct Haptics: Codable, Equatable, Sendable {
        public var keyDown: Tap
        public var keyUp: Tap
        public var dialTick: Tap
        public var sliderTick: Tap
    }

    public var soundPack: String
    public var keycap: Keycap
    public var sounds: Sounds
    public var haptics: Haptics
    /// The dial clicks once per this many steps.
    public var dialTickEvery: Int
    /// The faders click once per this many hundredths.
    public var sliderTickEvery: Int

    public static func named(_ soundPack: String) -> InteractionProfile {
        all.first { $0.soundPack == soundPack } ?? retroMechanical
    }

    public static let all = [retroMechanical, minimalSoft, darkSoftTouch, colorPop]

    /// Retro Original: a mechanical keycap, a vintage switch, a firm dial click.
    public static let retroMechanical = InteractionProfile(
        soundPack: "retro-mechanical",
        keycap: Keycap(travel: 0.04, faceEnd: 0.905, pressShade: 0.05, wellShadow: 0.45),
        sounds: Sounds(
            keyDown: ClickSpec(duration: 0.045, bodyHz: 1150, bodyDecay: 0.009, bodyLevel: 0.7,
                               noiseDecay: 0.004, noiseLevel: 1.0, noiseCutoffHz: 5200, gain: 0.85),
            keyUp: ClickSpec(duration: 0.035, bodyHz: 1700, bodyDecay: 0.006, bodyLevel: 0.45,
                             noiseDecay: 0.003, noiseLevel: 0.8, noiseCutoffHz: 6500, gain: 0.45),
            dialTick: ClickSpec(duration: 0.022, bodyHz: 2300, pitchDrop: 0.1, bodyDecay: 0.004, bodyLevel: 0.6,
                                noiseDecay: 0.002, noiseLevel: 0.7, noiseCutoffHz: 7000, gain: 0.4),
            sliderTick: ClickSpec(duration: 0.016, bodyHz: 1500, pitchDrop: 0.1, bodyDecay: 0.003, bodyLevel: 0.4,
                                  noiseDecay: 0.002, noiseLevel: 0.5, noiseCutoffHz: 4000, gain: 0.18)),
        haptics: Haptics(keyDown: Tap(0.9, 0.75), keyUp: Tap(0.45, 0.6), dialTick: Tap(0.4, 0.9), sliderTick: Tap(0.25, 0.6)),
        dialTickEvery: 2, sliderTickEvery: 5)

    /// Minimal: a short, restrained click.
    public static let minimalSoft = InteractionProfile(
        soundPack: "minimal-soft",
        keycap: Keycap(travel: 0.03, faceEnd: 0.91, pressShade: 0.035, wellShadow: 0.3),
        sounds: Sounds(
            keyDown: ClickSpec(duration: 0.03, bodyHz: 900, bodyDecay: 0.006, bodyLevel: 0.8,
                               noiseDecay: 0.002, noiseLevel: 0.35, noiseCutoffHz: 3000, gain: 0.55),
            keyUp: ClickSpec(duration: 0.024, bodyHz: 1250, bodyDecay: 0.004, bodyLevel: 0.6,
                             noiseDecay: 0.002, noiseLevel: 0.25, noiseCutoffHz: 3500, gain: 0.3),
            dialTick: ClickSpec(duration: 0.016, bodyHz: 1900, pitchDrop: 0.05, bodyDecay: 0.003, bodyLevel: 0.7,
                                noiseDecay: 0.001, noiseLevel: 0.25, noiseCutoffHz: 4000, gain: 0.28),
            sliderTick: ClickSpec(duration: 0.012, bodyHz: 1400, pitchDrop: 0.05, bodyDecay: 0.002, bodyLevel: 0.5,
                                  noiseDecay: 0.001, noiseLevel: 0.2, noiseCutoffHz: 3000, gain: 0.12)),
        haptics: Haptics(keyDown: Tap(0.6, 0.5), keyUp: Tap(0.3, 0.4), dialTick: Tap(0.3, 0.7), sliderTick: Tap(0.2, 0.5)),
        dialTickEvery: 2, sliderTickEvery: 5)

    /// Dark Soft Touch: a low, heavy keycap and a precise knob click.
    public static let darkSoftTouch = InteractionProfile(
        soundPack: "dark-soft-touch",
        keycap: Keycap(travel: 0.045, faceEnd: 0.9, pressShade: 0.06, wellShadow: 0.5),
        sounds: Sounds(
            keyDown: ClickSpec(duration: 0.06, bodyHz: 420, pitchDrop: 0.3, bodyDecay: 0.016, bodyLevel: 1.0,
                               noiseDecay: 0.005, noiseLevel: 0.5, noiseCutoffHz: 1800, gain: 0.9),
            keyUp: ClickSpec(duration: 0.04, bodyHz: 620, pitchDrop: 0.2, bodyDecay: 0.009, bodyLevel: 0.7,
                             noiseDecay: 0.003, noiseLevel: 0.35, noiseCutoffHz: 2200, gain: 0.45),
            dialTick: ClickSpec(duration: 0.018, bodyHz: 2600, pitchDrop: 0.05, bodyDecay: 0.003, bodyLevel: 0.6,
                                noiseDecay: 0.0015, noiseLevel: 0.5, noiseCutoffHz: 6000, gain: 0.35),
            sliderTick: ClickSpec(duration: 0.014, bodyHz: 900, pitchDrop: 0.1, bodyDecay: 0.003, bodyLevel: 0.5,
                                  noiseDecay: 0.002, noiseLevel: 0.3, noiseCutoffHz: 2000, gain: 0.15)),
        haptics: Haptics(keyDown: Tap(1.0, 0.35), keyUp: Tap(0.5, 0.3), dialTick: Tap(0.35, 0.95), sliderTick: Tap(0.25, 0.4)),
        dialTickEvery: 2, sliderTickEvery: 5)

    /// Color Pop: a light, bright keycap, a soft pop, a delicate dial click.
    public static let colorPop = InteractionProfile(
        soundPack: "color-pop",
        keycap: Keycap(travel: 0.035, faceEnd: 0.905, pressShade: 0.03, wellShadow: 0.25),
        sounds: Sounds(
            keyDown: ClickSpec(duration: 0.04, bodyHz: 760, pitchDrop: -0.35, bodyDecay: 0.01, bodyLevel: 1.0,
                               noiseDecay: 0.002, noiseLevel: 0.3, noiseCutoffHz: 4500, gain: 0.7),
            keyUp: ClickSpec(duration: 0.03, bodyHz: 1500, pitchDrop: 0.25, bodyDecay: 0.006, bodyLevel: 0.7,
                             noiseDecay: 0.002, noiseLevel: 0.25, noiseCutoffHz: 5000, gain: 0.35),
            dialTick: ClickSpec(duration: 0.014, bodyHz: 3100, pitchDrop: 0.05, bodyDecay: 0.002, bodyLevel: 0.7,
                                noiseDecay: 0.001, noiseLevel: 0.3, noiseCutoffHz: 7000, gain: 0.25),
            sliderTick: ClickSpec(duration: 0.012, bodyHz: 2000, pitchDrop: 0.05, bodyDecay: 0.002, bodyLevel: 0.5,
                                  noiseDecay: 0.001, noiseLevel: 0.2, noiseCutoffHz: 5000, gain: 0.12)),
        haptics: Haptics(keyDown: Tap(0.65, 0.85), keyUp: Tap(0.35, 0.8), dialTick: Tap(0.25, 1.0), sliderTick: Tap(0.2, 0.8)),
        dialTickEvery: 2, sliderTickEvery: 5)
}
