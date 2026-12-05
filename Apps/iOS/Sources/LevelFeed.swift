import SwiftUI
import DuoPadKit

/// The live audio levels the meter needle and the LCD bars show.
///
/// Kept apart from `AppModel` so that twenty updates a second redraw only
/// the needle and the bars, not the whole pad.
@MainActor
final class LevelFeed: ObservableObject {
    @Published private(set) var levels = AudioLevels.silence

    private var smoother = LevelSmoother()
    private var lastPush = Date.distantPast
    private var fallTask: Task<Void, Never>?
    private var demoTask: Task<Void, Never>?

    /// A measurement from the Mac.
    func push(_ next: AudioLevels) {
        lastPush = Date()
        levels = smoother.push(next)
        guard fallTask == nil else { return }
        // If the Mac goes quiet or away, let the needle fall back to rest
        // instead of freezing where it was.
        fallTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard Date().timeIntervalSince(self.lastPush) > 0.4 else { continue }
                let bands = Array(repeating: 0.0, count: self.levels.bands.count)
                self.levels = self.smoother.push(AudioLevels(level: 0, bands: bands))
                if self.levels.level < 0.005 {
                    self.levels = AudioLevels(level: 0, bands: bands)
                    break
                }
            }
            self?.fallTask = nil
        }
    }

    /// Made-up movement for demo mode, where there is no Mac to measure.
    /// The screen says DEMO while this runs.
    func startDemo() {
        demoTask?.cancel()
        demoTask = Task { [weak self] in
            var t = 0.0
            while let self, !Task.isCancelled {
                t += 1.0 / 15
                let beat = 0.5 + 0.5 * sin(t * 6.3)
                let bands = (0..<SpectrumAnalyzer.defaultBandCount).map { i -> Double in
                    let shape = 0.75 - 0.03 * Double(i)
                    return max(0.05, shape * (0.45 + 0.55 * abs(sin(t * 3 + Double(i) * 1.7))) * (0.7 + 0.3 * beat))
                }
                self.push(AudioLevels(level: 0.55 + 0.2 * beat + 0.05 * sin(t * 12.7), bands: bands))
                try? await Task.sleep(nanoseconds: 66_000_000)
            }
        }
    }

    func stopDemo() {
        demoTask?.cancel()
        demoTask = nil
    }
}
