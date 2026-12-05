import AVFoundation
import CoreHaptics
import UIKit
import DuoPadKit

/// What the user chose for sound and touch feedback.
struct FeedbackSettings: Equatable {
    var soundEnabled = true
    /// 0...1
    var soundVolume = 0.7
    var hapticEnabled = true
}

/// Click sounds and haptics for keys, the dial and the faders.
///
/// Sounds are made from the active theme's `InteractionProfile` when the
/// profile is set, so there are no audio files. They play in the ambient
/// audio session: they mix with music and stay silent when the phone's
/// silent switch is on.
@MainActor
final class FeedbackEngine {
    static let shared = FeedbackEngine()

    enum Cue: Hashable {
        case keyDown, keyUp, dialTick, sliderTick, longPress, success, error
    }

    /// Read on every cue.
    /// TODO(core): point this at the shared preferences after the merge:
    /// `FeedbackEngine.shared.settings = { [weak model] in ... model.prefs ... }`
    var settings: () -> FeedbackSettings = { FeedbackSettings() }

    private(set) var profile = InteractionProfile.retroMechanical

    private let audio = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [Cue: AVAudioPCMBuffer] = [:]
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
    private var audioIsSetUp = false
    private var lastTickAt = 0.0

    private var haptics: CHHapticEngine?
    private var hapticsRunning = false
    private let supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    private init() {
        render()
    }

    /// Switches every sound and haptic to a theme's sound pack.
    func use(soundPack: String) {
        let next = InteractionProfile.named(soundPack)
        guard next != profile else { return }
        profile = next
        render()
    }

    /// Starts the audio and haptic engines ahead of the first touch, so the
    /// first click is not late. Safe to call again, for example each time
    /// the app comes to the front.
    func prepare() {
        let now = settings()
        if now.soundEnabled { startAudio() }
        if now.hapticEnabled { startHaptics() }
    }

    func play(_ cue: Cue) {
        let now = settings()
        // The dial and the faders can ask for clicks faster than they can
        // be told apart.
        if cue == .dialTick || cue == .sliderTick {
            let time = CACurrentMediaTime()
            guard time - lastTickAt >= 0.018 else { return }
            lastTickAt = time
        }
        if now.soundEnabled, now.soundVolume > 0 { sound(cue, volume: Float(now.soundVolume)) }
        if now.hapticEnabled { haptic(cue) }
    }

    // MARK: Sound

    private func render() {
        guard let format else { return }
        let specs: [Cue: ClickSpec] = [
            .keyDown: profile.sounds.keyDown,
            .keyUp: profile.sounds.keyUp,
            .dialTick: profile.sounds.dialTick,
            .sliderTick: profile.sounds.sliderTick,
        ]
        buffers = [:]
        for (cue, spec) in specs {
            let samples = ClickSynth.render(spec, sampleRate: format.sampleRate)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
                  let channel = buffer.floatChannelData?[0] else { continue }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            for (i, sample) in samples.enumerated() { channel[i] = sample }
            buffers[cue] = buffer
        }
    }

    private func startAudio() {
        guard let format else { return }
        if !audioIsSetUp {
            audioIsSetUp = true
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            // Several players, so a new click does not cut the last one off.
            for _ in 0..<4 {
                let player = AVAudioPlayerNode()
                audio.attach(player)
                audio.connect(player, to: audio.mainMixerNode, format: format)
                players.append(player)
            }
            NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: audio, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.startAudio() }
            }
        }
        guard !audio.isRunning else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        audio.prepare()
        try? audio.start()
    }

    private func sound(_ cue: Cue, volume: Float) {
        // Long press, success and error are felt, not heard.
        guard let buffer = buffers[cue] else { return }
        startAudio()
        guard audio.isRunning, !players.isEmpty else { return }
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.volume = volume
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    // MARK: Haptics

    private func startHaptics() {
        guard supportsHaptics, !hapticsRunning else { return }
        if haptics == nil {
            guard let engine = try? CHHapticEngine() else { return }
            engine.playsHapticsOnly = true
            engine.isAutoShutdownEnabled = true
            engine.stoppedHandler = { [weak self] _ in
                Task { @MainActor in self?.hapticsRunning = false }
            }
            engine.resetHandler = { [weak self] in
                Task { @MainActor in
                    self?.hapticsRunning = false
                    self?.startHaptics()
                }
            }
            haptics = engine
        }
        do {
            try haptics?.start()
            hapticsRunning = true
        } catch {
            hapticsRunning = false
        }
    }

    private func haptic(_ cue: Cue) {
        let taps: [(InteractionProfile.Tap, TimeInterval)]
        switch cue {
        case .keyDown: taps = [(profile.haptics.keyDown, 0)]
        case .keyUp: taps = [(profile.haptics.keyUp, 0)]
        case .dialTick: taps = [(profile.haptics.dialTick, 0)]
        case .sliderTick: taps = [(profile.haptics.sliderTick, 0)]
        case .longPress: taps = [(.init(0.8, 0.3), 0), (.init(0.5, 0.3), 0.09)]
        case .success: taps = [(.init(0.5, 0.6), 0)]
        case .error: taps = [(.init(1, 0.4), 0), (.init(1, 0.4), 0.1), (.init(0.8, 0.4), 0.2)]
        }
        guard supportsHaptics else {
            // Devices without the haptic engine get the plain system tap.
            if cue == .error {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            } else if cue != .keyUp {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            return
        }
        startHaptics()
        guard hapticsRunning, let haptics else { return }
        let events = taps.map { tap, time in
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(tap.intensity)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(tap.sharpness)),
            ], relativeTime: time)
        }
        do {
            let pattern = try CHHapticPattern(events: events, parameters: [])
            try haptics.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            // The engine stopped between the check and the call. The next
            // cue starts it again.
            hapticsRunning = false
        }
    }
}
