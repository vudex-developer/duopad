import Foundation

/// The recipe for one click: a short burst of filtered noise (the contact)
/// over a quickly fading tone (the body of the switch). Themes differ only
/// in these numbers, so a new theme needs no audio files.
public struct ClickSpec: Codable, Equatable, Sendable {
    /// Seconds.
    public var duration: Double
    /// Pitch of the body tone at its start.
    public var bodyHz: Double
    /// How far the body tone falls in pitch by the end, 0...1.
    public var pitchDrop: Double
    /// Seconds for the body to fade to about a third.
    public var bodyDecay: Double
    public var bodyLevel: Double
    public var noiseDecay: Double
    public var noiseLevel: Double
    /// Lower values make the contact duller.
    public var noiseCutoffHz: Double
    /// Peak level of the finished click, 0...1.
    public var gain: Double

    public init(duration: Double, bodyHz: Double, pitchDrop: Double = 0.2, bodyDecay: Double,
                bodyLevel: Double, noiseDecay: Double, noiseLevel: Double, noiseCutoffHz: Double,
                gain: Double) {
        self.duration = duration
        self.bodyHz = bodyHz
        self.pitchDrop = pitchDrop
        self.bodyDecay = bodyDecay
        self.bodyLevel = bodyLevel
        self.noiseDecay = noiseDecay
        self.noiseLevel = noiseLevel
        self.noiseCutoffHz = noiseCutoffHz
        self.gain = gain
    }
}

public enum ClickSynth {
    /// Mono samples in -1...1. The same spec always gives the same samples.
    public static func render(_ spec: ClickSpec, sampleRate: Double = 44_100) -> [Float] {
        let count = max(1, Int(spec.duration * sampleRate))
        var samples = [Float](repeating: 0, count: count)
        var seed: UInt32 = 0x2545_F491
        var low = 0.0
        let alpha = 1 - exp(-2 * Double.pi * spec.noiseCutoffHz / sampleRate)
        var phase = 0.0
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let progress = Double(i) / Double(count)
            let hz = spec.bodyHz * (1 - spec.pitchDrop * progress)
            phase += 2 * Double.pi * hz / sampleRate
            let body = sin(phase) * exp(-t / max(spec.bodyDecay, 1e-4)) * spec.bodyLevel
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let white = Double(seed >> 8) / Double(1 << 24) * 2 - 1
            low += alpha * (white - low)
            let noise = low * exp(-t / max(spec.noiseDecay, 1e-4)) * spec.noiseLevel
            samples[i] = Float(body + noise)
        }
        // No step at either end, or the speaker adds a tick of its own.
        let fade = min(count / 2, Int(0.002 * sampleRate))
        if fade > 0 {
            for i in 0..<fade {
                let k = Float(i) / Float(fade)
                samples[i] *= k
                samples[count - 1 - i] *= k
            }
        }
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        if peak > 0 {
            let scale = Float(spec.gain) / peak
            for i in 0..<count { samples[i] *= scale }
        }
        return samples
    }
}
