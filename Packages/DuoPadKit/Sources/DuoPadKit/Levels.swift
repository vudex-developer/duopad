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
/// Foundation only, so the desktop app on any OS can use it. A small
/// radix-2 FFT gives the spectrum, and each band adds up everything
/// between its edges, so a note anywhere in a band moves that band's bar.
public enum SpectrumAnalyzer {
    public static let defaultBandCount = 13
    /// Anything quieter than this, relative to full scale, reads as zero.
    public static let floorDB = -60.0
    /// Music carries less energy the higher you go. Each band is lifted by
    /// this much per octave above 1 kHz (and lowered below it) so the bars
    /// on the right move as much as the ones on the left.
    public static let tiltDBPerOctave = 3.0

    /// Band centres spaced evenly on a log scale, the way hearing works.
    public static func centers(bandCount: Int, low: Double = 60, high: Double = 12_000) -> [Double] {
        guard bandCount > 1 else { return [low] }
        let ratio = pow(high / low, 1 / Double(bandCount - 1))
        return (0..<bandCount).map { low * pow(ratio, Double($0)) }
    }

    /// - Parameter samples: one channel, -1...1. The newest power-of-two
    ///   block is used; 2,048 samples gives usable low bands.
    public static func analyze(samples: [Float], sampleRate: Double,
                               bandCount: Int = defaultBandCount) -> AudioLevels {
        let silent = AudioLevels(level: 0, bands: Array(repeating: 0, count: bandCount))
        guard samples.count >= 64, sampleRate > 0, bandCount > 0 else { return silent }
        var n = 64
        while n * 2 <= min(samples.count, 4096) { n *= 2 }
        let block = samples.suffix(n)

        var sumSquares = 0.0
        var re = [Double](repeating: 0, count: n)
        var im = [Double](repeating: 0, count: n)
        for (i, sample) in block.enumerated() {
            let x = Double(sample)
            sumSquares += x * x
            // Hann window, so a tone does not smear across the whole spectrum.
            re[i] = x * (0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(n - 1)))
        }
        let rms = (sumSquares / Double(n)).squareRoot()
        guard rms > 0 else { return silent }
        fft(&re, &im)

        let centres = centers(bandCount: bandCount)
        let step = bandCount > 1 ? (centres[1] / centres[0]).squareRoot() : 2.0.squareRoot()
        let binWidth = sampleRate / Double(n)
        let bands = centres.map { centre -> Double in
            guard centre < sampleRate / 2 else { return 0 }
            var first = Int((centre / step / binWidth).rounded(.up))
            var last = Int((centre * step / binWidth).rounded(.down))
            // A band narrower than one bin still takes the bin nearest its centre.
            if last < first { first = Int((centre / binWidth).rounded()); last = first }
            first = max(1, first)
            last = min(n / 2 - 1, last)
            guard first <= last else { return 0 }
            var power = 0.0
            for k in first...last { power += re[k] * re[k] + im[k] * im[k] }
            // A full-scale sine through a Hann window puts (n/4)^2 * 1.5 of
            // power into its three bins.
            let amplitude = (power / 1.5).squareRoot() / (Double(n) / 4)
            let tilt = min(12, max(-12, tiltDBPerOctave * log2(centre / 1000)))
            return unit(amplitude * pow(10, tilt / 20))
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

    /// In-place radix-2 FFT. `re.count` must be a power of two.
    static func fft(_ re: inout [Double], _ im: inout [Double]) {
        let n = re.count
        var j = 0
        for i in 1..<n {
            var bit = n >> 1
            while j & bit != 0 { j ^= bit; bit >>= 1 }
            j ^= bit
            if i < j { re.swapAt(i, j); im.swapAt(i, j) }
        }
        var length = 2
        while length <= n {
            let angle = -2 * Double.pi / Double(length)
            let wRe = cos(angle), wIm = sin(angle)
            var start = 0
            while start < n {
                var curRe = 1.0, curIm = 0.0
                for k in 0..<(length / 2) {
                    let a = start + k, b = a + length / 2
                    let tRe = re[b] * curRe - im[b] * curIm
                    let tIm = re[b] * curIm + im[b] * curRe
                    re[b] = re[a] - tRe; im[b] = im[a] - tIm
                    re[a] += tRe; im[a] += tIm
                    let nextRe = curRe * wRe - curIm * wIm
                    curIm = curRe * wIm + curIm * wRe
                    curRe = nextRe
                }
                start += length
            }
            length <<= 1
        }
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
