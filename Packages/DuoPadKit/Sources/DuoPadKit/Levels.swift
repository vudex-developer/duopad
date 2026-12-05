import Foundation

/// How loud the desktop's audio output is right now, for the meter needle
/// and the level bars. Sent many times a second while sound plays.
public struct AudioLevels: Codable, Equatable, Sendable {
    /// Overall loudness, 0 (silence) to 1 (full scale).
    public var level: Double
    /// Loudness per frequency band, low to high, each 0 to 1.
    public var bands: [Double]

    public init(level: Double, bands: [Double]) {
        self.level = min(1, max(0, level))
        self.bands = bands.map { min(1, max(0, $0)) }
    }

    public static let silence = AudioLevels(level: 0, bands: [])
}

/// Turns a short block of audio samples into `AudioLevels`.
///
/// Foundation only, so the desktop app on any OS can use it. It measures a
/// handful of bands with the Goertzel algorithm, which is cheap for so few
/// bands and needs no FFT library.
public enum SpectrumAnalyzer {
    public static let defaultBandCount = 13
    /// Anything quieter than this, relative to full scale, reads as zero.
    public static let floorDB = -60.0

    /// Band centres spaced evenly on a log scale, the way hearing works.
    public static func centers(bandCount: Int, low: Double = 60, high: Double = 12_000) -> [Double] {
        guard bandCount > 1 else { return [low] }
        let ratio = pow(high / low, 1 / Double(bandCount - 1))
        return (0..<bandCount).map { low * pow(ratio, Double($0)) }
    }

    /// - Parameter samples: one channel, -1...1. A block of about 1,024 to
    ///   2,048 samples gives usable low bands.
    public static func analyze(samples: [Float], sampleRate: Double,
                               bandCount: Int = defaultBandCount) -> AudioLevels {
        let n = samples.count
        guard n >= 64, sampleRate > 0 else {
            return AudioLevels(level: 0, bands: Array(repeating: 0, count: bandCount))
        }

        var sumSquares = 0.0
        var windowed = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let x = Double(samples[i])
            sumSquares += x * x
            // Hann window, so a tone between two bands does not smear across all of them.
            windowed[i] = x * (0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(n - 1)))
        }
        let rms = (sumSquares / Double(n)).squareRoot()

        let bands = centers(bandCount: bandCount).map { frequency -> Double in
            guard frequency < sampleRate / 2 else { return 0 }
            let coefficient = 2 * cos(2 * Double.pi * frequency / sampleRate)
            var s1 = 0.0, s2 = 0.0
            for x in windowed {
                let s0 = x + coefficient * s1 - s2
                s2 = s1
                s1 = s0
            }
            let power = max(0, s1 * s1 + s2 * s2 - coefficient * s1 * s2)
            // A full-scale sine through a Hann window peaks at n / 4.
            let amplitude = power.squareRoot() / (Double(n) / 4)
            return unit(amplitude)
        }
        // A full-scale sine has an RMS of 0.707; scale so it reads as 1.
        return AudioLevels(level: unit(rms * 2.0.squareRoot()), bands: bands)
    }

    /// Maps linear amplitude to 0...1 on a decibel scale from `floorDB` to 0 dB.
    static func unit(_ amplitude: Double) -> Double {
        guard amplitude > 0 else { return 0 }
        let db = 20 * log10(amplitude)
        return min(1, max(0, (db - floorDB) / -floorDB))
    }
}

/// Meter movement: rises fast, falls slowly, like a real needle.
public struct LevelSmoother: Sendable {
    public private(set) var value = AudioLevels.silence
    public var attack: Double
    public var release: Double

    public init(attack: Double = 0.6, release: Double = 0.18) {
        self.attack = attack
        self.release = release
    }

    public mutating func push(_ next: AudioLevels) -> AudioLevels {
        func ease(_ from: Double, _ to: Double) -> Double {
            from + (to - from) * (to > from ? attack : release)
        }
        var bands = next.bands
        if value.bands.count == bands.count {
            for i in bands.indices { bands[i] = ease(value.bands[i], bands[i]) }
        }
        value = AudioLevels(level: ease(value.level, next.level), bands: bands)
        return value
    }
}
