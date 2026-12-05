import XCTest
@testable import DuoPadKit

final class ProtocolTests: XCTestCase {
    func testEveryMessageRoundTrips() throws {
        let messages: [PadMessage] = [
            .hello(.init(deviceID: "d1", deviceName: "루크의 듀오", clientNonce: "aa")),
            .challenge(.init(serverNonce: "bb", serverProof: "cc")),
            .auth(.init(proof: "dd")),
            .welcome(.init(desktopName: "MacBook", platform: "macOS")),
            .reject(.init(reason: .badProof)),
            .deck(DefaultDeck.mac.face),
            .keyPress(.init(keyID: "k.mute")),
            .dialChange(.init(dialID: "dial.volume", value: 0.25)),
            .tileAction(.init(timer: .reset)),
            .tiles(DefaultDeck.demoTiles),
        ]
        for message in messages {
            XCTAssertEqual(try PadCodec.decode(try PadCodec.encode(message)), message)
        }
    }

    func testWireShape() throws {
        let text = try PadCodec.encode(.keyPress(.init(keyID: "k1")))
        XCTAssertEqual(text, #"{"payload":{"keyID":"k1"},"type":"keyPress","v":1}"#)
    }

    func testRejectsOtherVersionsAndGarbage() {
        XCTAssertThrowsError(try PadCodec.decode(#"{"v":2,"type":"keyPress","payload":{"keyID":"k"}}"#)) {
            XCTAssertEqual($0 as? PadCodecError, .unsupportedVersion(2))
        }
        XCTAssertThrowsError(try PadCodec.decode(#"{"v":1,"type":"runScript","payload":{}}"#))
        XCTAssertThrowsError(try PadCodec.decode("not json"))
    }

    func testDialValueIsClamped() {
        XCTAssertEqual(PadMessage.DialChange(dialID: "d", value: 7).value, 1)
        XCTAssertEqual(PadMessage.DialChange(dialID: "d", value: -1).value, 0)
    }

    func testDeckFaceCarriesNoActions() throws {
        let text = try PadCodec.encode(.deck(DefaultDeck.mac.face))
        XCTAssertFalse(text.contains("shortcut"))
        XCTAssertFalse(text.contains("launchApp"))
        XCTAssertFalse(text.contains("com.apple.Safari"))
    }
}

final class DeckTests: XCTestCase {
    func testActionLookup() {
        XCTAssertEqual(DefaultDeck.mac.action(forKey: "k.mute"), .media(.mute))
        XCTAssertEqual(DefaultDeck.mac.action(forKey: "m.timerreset"), .timer(.reset))
        XCTAssertNil(DefaultDeck.mac.action(forKey: "nope"))
    }

    func testDefaultDeckKeyIDsAreUnique() {
        let ids = DefaultDeck.mac.pages.flatMap { $0.bindings.map(\.id) }
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testEmphasisIsOptionalOnTheWire() throws {
        let plain = try JSONEncoder().encode(PadKey(id: "k", title: "t", symbol: "s"))
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("emphasis"))
        // Decks saved before emphasis existed still load.
        let old = ##"{"id":"k","title":"t","symbol":"s","tint":"#000000"}"##
        XCTAssertNil(try JSONDecoder().decode(PadKey.self, from: Data(old.utf8)).emphasis)
        XCTAssertEqual(DefaultDeck.mac.face.pages[0].keys.first { $0.id == "k.mute" }?.emphasis, .accent)
    }

    func testBoundDeckSurvivesStorage() throws {
        let data = try JSONEncoder().encode(DefaultDeck.mac)
        XCTAssertEqual(try JSONDecoder().decode(BoundDeck.self, from: data), DefaultDeck.mac)
    }
}

final class PostureTests: XCTestCase {
    // Point sizes from the plan: cover 466 x 678, inner 669 x 951.
    func testDuoCoverScreen() {
        XCTAssertEqual(PostureResolver.resolve(hinge: .closed, width: 466, height: 678), .cover)
    }

    func testDuoInnerScreen() {
        XCTAssertEqual(PostureResolver.resolve(hinge: .fullyOpen, width: 669, height: 951), .flat)
        XCTAssertEqual(PostureResolver.resolve(hinge: .partiallyOpen, width: 669, height: 951), .tabletop)
        XCTAssertEqual(PostureResolver.resolve(hinge: .partiallyOpen, width: 951, height: 669), .tabletop)
    }

    func testSplitViewOnInnerScreenFallsBackToCompact() {
        XCTAssertEqual(PostureResolver.resolve(hinge: .fullyOpen, width: 330, height: 951), .cover)
        XCTAssertEqual(PostureResolver.resolve(hinge: .partiallyOpen, width: 330, height: 951), .cover)
    }

    func testDevicesWithoutHinge() {
        XCTAssertEqual(PostureResolver.resolve(hinge: nil, width: 402, height: 874), .cover)   // iPhone
        XCTAssertEqual(PostureResolver.resolve(hinge: nil, width: 874, height: 402), .cover)   // iPhone landscape
        XCTAssertEqual(PostureResolver.resolve(hinge: nil, width: 834, height: 1194), .flat)   // iPad
    }

    func testGridCapacities() {
        XCTAssertEqual(PostureResolver.grid(for: .cover, width: 466, height: 678).capacity, 8)
        XCTAssertEqual(PostureResolver.grid(for: .cover, width: 280, height: 900).capacity, 6)
        XCTAssertEqual(PostureResolver.grid(for: .tabletop, width: 669, height: 475).capacity, 12)
        XCTAssertEqual(PostureResolver.grid(for: .flat, width: 669, height: 951), GridSpec(columns: 4, rows: 5))
        XCTAssertEqual(PostureResolver.grid(for: .flat, width: 951, height: 669), GridSpec(columns: 5, rows: 4))
        XCTAssertEqual(PostureResolver.grid(for: .cover, width: 678, height: 466), GridSpec(columns: 4, rows: 2))
    }

    func testPagination() {
        let keys = (0..<18).map { PadKey(id: "k\($0)", title: "\($0)", symbol: "circle") }
        let screens = Paginator.screens(of: keys, capacity: 8)
        XCTAssertEqual(screens.map(\.count), [8, 8, 2])
        XCTAssertEqual(screens.flatMap { $0 }, keys)
        XCTAssertEqual(Paginator.screens(of: [], capacity: 8).count, 0)
        XCTAssertEqual(Paginator.screens(of: keys, capacity: 24).count, 1)
    }
}

final class TimerTests: XCTestCase {
    func testStopwatch() {
        var watch = Stopwatch()
        XCTAssertEqual(watch.elapsed(at: 100), 0)
        watch.apply(.toggle, at: 100)
        XCTAssertTrue(watch.isRunning)
        XCTAssertEqual(watch.elapsed(at: 130), 30)
        watch.apply(.toggle, at: 130)
        XCTAssertFalse(watch.isRunning)
        XCTAssertEqual(watch.elapsed(at: 500), 30)
        watch.apply(.toggle, at: 500)
        XCTAssertEqual(watch.tile(at: 515), TimerTile(elapsed: 45, isRunning: true))
        watch.apply(.reset, at: 520)
        XCTAssertEqual(watch.tile(at: 600), TimerTile(elapsed: 0, isRunning: false))
    }

    func testClockFormat() {
        XCTAssertEqual(ClockFormat.string(seconds: 0), "0:00")
        XCTAssertEqual(ClockFormat.string(seconds: 75.9), "1:15")
        XCTAssertEqual(ClockFormat.string(seconds: 3723), "1:02:03")
        XCTAssertEqual(ClockFormat.string(seconds: -5), "0:00")
    }
}

final class PairingTests: XCTestCase {
    let secret = String(repeating: "ab", count: 32)

    func testPairingURLRoundTrip() {
        let info = PairingInfo(serviceName: "루크의 MacBook Pro", host: "lukes-mbp.local", port: 51234,
                               secret: secret, desktopName: "루크의 MacBook Pro")
        XCTAssertEqual(PairingInfo(url: info.url), info)
        XCTAssertEqual(PairingInfo(string: "  " + info.url.absoluteString + "\n"), info)
    }

    func testPairingRejectsBadInput() {
        XCTAssertNil(PairingInfo(string: "https://example.com"))
        XCTAssertNil(PairingInfo(string: "duopad://pair?v=1&s=a&h=b&p=80&k=short"))
        XCTAssertNil(PairingInfo(string: "duopad://pair?v=1&s=a&h=b&p=99999&k=\(secret)"))
        XCTAssertNil(PairingInfo(string: "duopad://pair?v=9&s=a&h=b&p=80&k=\(secret)"))
        XCTAssertNil(PairingInfo(string: "duopad://other?v=1&s=a&h=b&p=80&k=\(secret)"))
    }

    func testHexRoundTrip() {
        XCTAssertEqual(Hex.decode("00ff10Ab"), [0, 255, 16, 171])
        XCTAssertEqual(Hex.encode([0, 255, 16, 171]), "00ff10ab")
        XCTAssertNil(Hex.decode("abc"))
        XCTAssertNil(Hex.decode("zz"))
    }

    // RFC 4231 test cases 1, 2 and 6 (key longer than the block size).
    func testHMACVectors() {
        func check(_ impl: ([UInt8], [UInt8]) -> [UInt8], _ name: String) {
            XCTAssertEqual(Hex.encode(impl(Array("Hi There".utf8), [UInt8](repeating: 0x0b, count: 20))),
                           "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7", name)
            XCTAssertEqual(Hex.encode(impl(Array("what do ya want for nothing?".utf8), Array("Jefe".utf8))),
                           "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843", name)
            XCTAssertEqual(Hex.encode(impl(Array("Test Using Larger Than Block-Size Key - Hash Key First".utf8),
                                           [UInt8](repeating: 0xaa, count: 131))),
                           "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54", name)
        }
        check({ HMACSHA256.authenticate($0, key: $1) }, "platform")
        check({ HMACSHA256.portable($0, key: $1) }, "portable")
    }

    func testSHA256Vectors() {
        XCTAssertEqual(Hex.encode(PortableSHA256.hash([])),
                       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(Hex.encode(PortableSHA256.hash(Array("abc".utf8))),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testHandshake() {
        let clientNonce = Handshake.randomHex(bytes: 16), serverNonce = Handshake.randomHex(bytes: 16)
        XCTAssertEqual(clientNonce.count, 32)
        XCTAssertNotEqual(clientNonce, serverNonce)

        let serverProof = Handshake.serverProof(secret: secret, clientNonce: clientNonce)
        XCTAssertTrue(Handshake.matches(serverProof, Handshake.serverProof(secret: secret, clientNonce: clientNonce)))

        let other = String(repeating: "cd", count: 32)
        XCTAssertFalse(Handshake.matches(serverProof, Handshake.serverProof(secret: other, clientNonce: clientNonce)))
        // A server proof can't be replayed as a client proof for the same nonce.
        XCTAssertFalse(Handshake.matches(serverProof, Handshake.clientProof(secret: secret, serverNonce: clientNonce)))
        XCTAssertFalse(Handshake.matches("abc", "abcd"))
    }
}

final class PlanTests: XCTestCase {
    func testFreePlan() {
        let free = PlanLimits(isPro: false)
        let pages = free.visiblePages(DefaultDeck.mac.face)
        XCTAssertEqual(pages.count, 1)
        XCTAssertEqual(pages[0].keys.count, 6)
        XCTAssertEqual(free.effectivePosture(.tabletop), .cover)
        XCTAssertEqual(free.effectivePosture(.flat), .cover)
        XCTAssertFalse(free.showsTiles)
        XCTAssertEqual(free.visiblePages(.empty).count, 0)
    }

    func testProPlan() {
        let pro = PlanLimits(isPro: true)
        XCTAssertEqual(pro.visiblePages(DefaultDeck.mac.face), DefaultDeck.mac.face.pages)
        XCTAssertEqual(pro.effectivePosture(.tabletop), .tabletop)
        XCTAssertTrue(pro.showsTiles)
    }
}

final class LevelsTests: XCTestCase {
    private func sine(_ frequency: Double, amplitude: Double, rate: Double = 48_000, count: Int = 2048) -> [Float] {
        (0..<count).map { Float(amplitude * sin(2 * Double.pi * frequency * Double($0) / rate)) }
    }

    func testSilenceReadsZero() {
        let levels = SpectrumAnalyzer.analyze(samples: [Float](repeating: 0, count: 1024), sampleRate: 48_000)
        XCTAssertEqual(levels.level, 0)
        XCTAssertEqual(levels.bands, [Double](repeating: 0, count: SpectrumAnalyzer.defaultBandCount))
    }

    func testFullScaleToneReadsFullInItsBand() {
        let centers = SpectrumAnalyzer.centers(bandCount: SpectrumAnalyzer.defaultBandCount)
        let target = 6   // about 850 Hz, where the tilt is close to nothing
        let levels = SpectrumAnalyzer.analyze(samples: sine(centers[target], amplitude: 1), sampleRate: 48_000)
        XCTAssertEqual(levels.level, 1, accuracy: 0.03)
        XCTAssertEqual(levels.bands[target], 1, accuracy: 0.05)
        XCTAssertEqual(levels.bands.firstIndex(of: levels.bands.max()!), target)
        XCTAssertLessThan(levels.bands[0], 0.4)
        XCTAssertLessThan(levels.bands[12], 0.4)
    }

    func testToneBetweenCentresStillMovesABar() {
        // 440 Hz and 3 kHz sit between band centres. Each must light one band.
        for (frequency, expected) in [(440.0, 4), (3000.0, 9)] {
            let levels = SpectrumAnalyzer.analyze(samples: sine(frequency, amplitude: 0.5), sampleRate: 48_000)
            let peak = levels.bands.firstIndex(of: levels.bands.max()!)!
            XCTAssertTrue(abs(peak - expected) <= 1, "\(frequency) Hz peaked in band \(peak)")
            XCTAssertGreaterThan(levels.bands[peak], 0.75)
        }
    }

    func testQuieterToneReadsLower() {
        let centers = SpectrumAnalyzer.centers(bandCount: SpectrumAnalyzer.defaultBandCount)
        let loud = SpectrumAnalyzer.analyze(samples: sine(centers[4], amplitude: 0.5), sampleRate: 44_100)
        let quiet = SpectrumAnalyzer.analyze(samples: sine(centers[4], amplitude: 0.05), sampleRate: 44_100)
        XCTAssertGreaterThan(loud.level, quiet.level)
        // 20 dB apart on a 60 dB scale is a third of the scale.
        XCTAssertEqual(loud.bands[4] - quiet.bands[4], 1.0 / 3, accuracy: 0.03)
    }

    func testLevelsTravelOnTheWire() throws {
        let message = PadMessage.levels(AudioLevels(level: 0.5, bands: [0.1, 0.9]))
        let data = try JSONEncoder().encode(message)
        XCTAssertEqual(try JSONDecoder().decode(PadMessage.self, from: data), message)
    }

    func testSmootherRisesFasterThanItFalls() {
        var smoother = LevelSmoother()
        let up = smoother.push(AudioLevels(level: 1, bands: [1])).level
        let down = smoother.push(AudioLevels(level: 0, bands: [0])).level
        XCTAssertGreaterThan(up, 0.5)
        XCTAssertGreaterThan(down, up * 0.7)
    }
}

final class InteractionTests: XCTestCase {
    func testTapFiresOnceOnRelease() {
        var key = KeyTouchMachine()
        XCTAssertEqual(key.down(at: 0), [.pressDown])
        XCTAssertTrue(key.isCapDown)
        XCTAssertEqual(key.down(at: 0.01), [], "a second finger does not press again")
        XCTAssertEqual(key.up(inside: true, at: 0.1), [.pressUp, .fire])
        XCTAssertEqual(key.up(inside: true, at: 0.11), [], "one release, one command")
        XCTAssertFalse(key.isCapDown)
    }

    func testReleaseOutsideCancels() {
        var key = KeyTouchMachine()
        _ = key.down(at: 0)
        XCTAssertEqual(key.move(inside: false), [.pressUp])
        XCTAssertEqual(key.move(inside: false), [])
        XCTAssertEqual(key.up(inside: false, at: 0.2), [.cancelled])
        // Sliding back on presses the cap again and the release counts.
        _ = key.down(at: 1)
        _ = key.move(inside: false)
        XCTAssertEqual(key.move(inside: true), [.pressDown])
        XCTAssertEqual(key.up(inside: true, at: 1.3), [.pressUp, .fire])
    }

    func testSystemCancelRestoresWithoutCommand() {
        var key = KeyTouchMachine()
        _ = key.down(at: 0)
        XCTAssertEqual(key.cancel(), [.pressUp, .cancelled])
        XCTAssertEqual(key.cancel(), [])
        XCTAssertFalse(key.isTouching)
    }

    func testLongPressFiresOnceAndSwallowsTheRelease() {
        var key = KeyTouchMachine(longPressAfter: 0.5)
        _ = key.down(at: 0)
        XCTAssertEqual(key.poll(at: 0.3), [])
        XCTAssertEqual(key.poll(at: 0.5), [.longPress])
        XCTAssertEqual(key.poll(at: 0.9), [])
        XCTAssertEqual(key.up(inside: true, at: 1), [.pressUp])
        // Off the key when the timer runs out: no long press.
        _ = key.down(at: 2)
        _ = key.move(inside: false)
        XCTAssertEqual(key.poll(at: 3), [])
    }

    func testBounceAndBlockedKeysDoNotFire() {
        var key = KeyTouchMachine(refireGuard: 0.08)
        _ = key.down(at: 0)
        XCTAssertEqual(key.up(inside: true, at: 0.05), [.pressUp, .fire])
        _ = key.down(at: 0.06)
        XCTAssertEqual(key.up(inside: true, at: 0.09), [.pressUp, .cancelled])
        _ = key.down(at: 1)
        XCTAssertEqual(key.up(inside: true, at: 1.1, canFire: false), [.pressUp, .cancelled])
        XCTAssertEqual(key.down(at: 2, enabled: false), [])
        XCTAssertFalse(KeyFunctionState.pending.acceptsCommands)
        XCTAssertFalse(KeyFunctionState.disabled.acceptsCommands)
        XCTAssertTrue(KeyFunctionState.active.acceptsCommands)
    }

    func testFunctionStateFollowsTheDesktop() {
        XCTAssertEqual(KeyFunctionState.derive(actionID: "system.mute", muted: true), .active)
        XCTAssertEqual(KeyFunctionState.derive(actionID: "system.mute", muted: false), .idle)
        XCTAssertEqual(KeyFunctionState.derive(actionID: "system.mute"), .idle, "not reported")
        XCTAssertEqual(KeyFunctionState.derive(actionID: "media.playPause", playing: true, muted: false), .active)
        XCTAssertEqual(KeyFunctionState.derive(actionID: "keyboard.copy", playing: true, muted: true), .idle)
        XCTAssertEqual(KeyFunctionState.derive(actionID: nil, playing: true), .idle)
    }

    func testDialTurnsInWholeSteps() {
        var dial = DialTracker(sweep: 270, steps: 100)
        dial.begin(value: 0.5)
        XCTAssertNil(dial.drag(dx: 0, dy: -50, radius: 50), "the first touch only sets the start")
        // A quarter turn clockwise (up to right) is a third of the sweep.
        let change = dial.drag(dx: 50, dy: 0, radius: 50)
        XCTAssertEqual(change?.value ?? 0, 0.83, accuracy: 0.0001)
        XCTAssertEqual(change?.ticks, 33)
        // Less than half a step: nothing.
        XCTAssertNil(dial.drag(dx: 50, dy: 0.1, radius: 50))
        // Stops at the end.
        XCTAssertEqual(dial.drag(dx: -50, dy: 1, radius: 50)?.value, 1)
        XCTAssertNil(dial.drag(dx: 0, dy: -50, radius: 50))
    }

    func testDialCrossesTheSeamAndIgnoresTheCentre() {
        XCTAssertEqual(DialTracker.shortest(from: 170, to: -170), 20)
        XCTAssertEqual(DialTracker.shortest(from: -170, to: 170), -20)
        var dial = DialTracker()
        dial.begin(value: 0.5)
        _ = dial.drag(dx: -50, dy: -5, radius: 50)
        let change = dial.drag(dx: -50, dy: 5, radius: 50)
        XCTAssertNotNil(change)
        XCTAssertLessThan(change?.value ?? 1, 0.5, "anticlockwise across ±180° turns down")
        XCTAssertNil(dial.drag(dx: 1, dy: 1, radius: 50))
        XCTAssertNil(dial.drag(dx: 50, dy: 0, radius: 50), "after the centre the next touch is a new start")
    }

    func testJogWheelHasNoEnds() {
        var jog = DialTracker(sweep: 360, steps: 24, isEndless: true)
        jog.begin(value: 0)
        _ = jog.drag(dx: 0, dy: -50, radius: 50)
        var ticks = 0
        for degrees in stride(from: -80.0, through: 630, by: 10) {
            let r = degrees * .pi / 180
            ticks += jog.drag(dx: 50 * cos(r), dy: 50 * sin(r), radius: 50)?.ticks ?? 0
        }
        XCTAssertEqual(ticks, 48, "two full turns")
    }

    func testFaderKeepsItsGrabPoint() {
        var fader = SliderTracker()
        fader.begin(touch: 104, handle: 100, handleHalfWidth: 10)
        XCTAssertEqual(fader.value(touch: 104, start: 0, end: 200), 0.5, accuracy: 0.0001)
        XCTAssertEqual(fader.value(touch: 154, start: 0, end: 200), 0.75, accuracy: 0.0001)
        fader.end()
        // On the bare track the handle goes to the finger.
        fader.begin(touch: 160, handle: 100, handleHalfWidth: 10)
        XCTAssertEqual(fader.value(touch: 160, start: 0, end: 200), 0.8, accuracy: 0.0001)
        XCTAssertEqual(fader.value(touch: 900, start: 0, end: 200), 1)
        XCTAssertEqual(fader.value(touch: -5, start: 0, end: 200), 0)
    }

    func testClicksAreShortCleanAndRepeatable() {
        for profile in InteractionProfile.all {
            for spec in [profile.sounds.keyDown, profile.sounds.keyUp, profile.sounds.dialTick, profile.sounds.sliderTick] {
                let samples = ClickSynth.render(spec)
                XCTAssertEqual(samples.count, Int(spec.duration * 44_100))
                XCTAssertLessThanOrEqual(spec.duration, 0.08)
                let peak = samples.map { abs($0) }.max() ?? 0
                XCTAssertEqual(Double(peak), spec.gain, accuracy: 0.001)
                XCTAssertEqual(samples.first, 0)
                XCTAssertEqual(samples.last, 0)
                XCTAssertFalse(samples.contains { $0.isNaN })
                XCTAssertEqual(samples, ClickSynth.render(spec))
            }
        }
    }

    func testProfilesByName() throws {
        XCTAssertEqual(Set(InteractionProfile.all.map(\.soundPack)).count, 4)
        XCTAssertEqual(InteractionProfile.named("color-pop").soundPack, "color-pop")
        XCTAssertEqual(InteractionProfile.named("no-such-pack"), .retroMechanical)
        for profile in InteractionProfile.all {
            // The cap may not sink further than its visible side is tall.
            XCTAssertLessThan(profile.keycap.travel, 1 - profile.keycap.faceEnd)
            let data = try JSONEncoder().encode(profile)
            XCTAssertEqual(try JSONDecoder().decode(InteractionProfile.self, from: data), profile)
        }
        XCTAssertLessThan(InteractionProfile.darkSoftTouch.sounds.keyDown.bodyHz,
                          InteractionProfile.colorPop.sounds.keyDown.bodyHz)
    }

    func testTimingsMatchTheSpec() {
        XCTAssertTrue((0.05...0.08).contains(InteractionTiming.pressDown))
        XCTAssertTrue((0.09...0.13).contains(InteractionTiming.release))
        XCTAssertTrue((0.12...0.18).contains(InteractionTiming.toggle))
        XCTAssertTrue((0.2...0.3).contains(InteractionTiming.themeTransition))
    }
}
