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
    func testFreeShowsEveryScreenAndPage() {
        let free = PlanLimits(isPro: false)
        XCTAssertEqual(free.visiblePages(DefaultDeck.mac.face), DefaultDeck.mac.face.pages)
        XCTAssertEqual(free.effectivePosture(.tabletop), .tabletop)
        XCTAssertEqual(free.effectivePosture(.flat), .flat)
        XCTAssertTrue(free.showsTiles)
        XCTAssertEqual(free.customKeyLimit, 6)
        XCTAssertNil(PlanLimits(isPro: true).customKeyLimit)
    }

    private func custom(_ n: Int) -> KeyBinding {
        KeyBinding(key: PadKey(id: "u.\(n)", title: "Mine \(n)", symbol: "star"), action: .openURL("https://example.com/\(n)"))
    }

    func testBuiltInKeysAreNotCustom() {
        var deck = DefaultDeck.mac
        XCTAssertEqual(CustomKeys.count(in: deck), 0)
        // Renaming, moving and deleting built-in keys uses no slot.
        deck.pages[0].bindings[0].key.title = "Go"
        deck.pages[0].bindings.swapAt(1, 2)
        deck.pages[0].bindings.removeLast()
        XCTAssertEqual(CustomKeys.count(in: deck), 0)
        // Changing what a built-in key does makes it the user's own.
        deck.pages[0].bindings[0].action = .openURL("https://example.com")
        XCTAssertEqual(CustomKeys.ids(in: deck), [deck.pages[0].bindings[0].id])
    }

    func testFreeLimitOnCustomKeys() {
        var deck = DefaultDeck.mac
        for n in 1...6 { deck.pages[0].bindings.append(custom(n)) }
        XCTAssertFalse(CustomKeys.canAdd(to: deck, limit: 6))
        XCTAssertTrue(CustomKeys.canAdd(to: deck, limit: nil))
        XCTAssertTrue(CustomKeys.lockedIDs(in: deck, limit: 6).isEmpty)

        var over = deck
        over.pages[1].bindings.append(custom(7))
        over.pages[1].bindings.append(custom(8))
        XCTAssertFalse(CustomKeys.permits(over, replacing: deck, limit: 6))
        XCTAssertTrue(CustomKeys.permits(over, replacing: deck, limit: nil))
        XCTAssertEqual(CustomKeys.lockedIDs(in: over, limit: 6), ["u.7", "u.8"])
        XCTAssertTrue(CustomKeys.lockedIDs(in: over, limit: nil).isEmpty)

        // A deck already over the limit can be edited as long as it does not grow.
        var tidied = over
        tidied.pages[1].bindings.removeLast()
        tidied.pages[0].bindings[0].key.title = "Renamed"
        XCTAssertTrue(CustomKeys.permits(tidied, replacing: over, limit: 6))

        let face = over.face(locking: CustomKeys.lockedIDs(in: over, limit: 6))
        let locked = face.pages.flatMap(\.keys).filter { $0.locked == true }.map(\.id)
        XCTAssertEqual(locked, ["u.7", "u.8"])
        XCTAssertNil(over.face.pages[0].keys[0].locked)
    }

    func testLockedFieldIsOptionalOnTheWire() throws {
        let old = ##"{"id":"k","title":"T","symbol":"s","tint":"#000000"}"##
        let key = try JSONDecoder().decode(PadKey.self, from: Data(old.utf8))
        XCTAssertNil(key.locked)
        let text = try PadCodec.encode(.plan(.init(isPro: true)))
        XCTAssertEqual(try PadCodec.decode(text), .plan(.init(isPro: true)))
    }
}

final class EntitlementTests: XCTestCase {
    func testRequirementStrings() throws {
        let all: [Requirement] = [.free, .pro, .pack("theme.minimal"), .proOrPack("lcd.oled")]
        XCTAssertEqual(all.map(\.string), ["free", "pro", "pack:theme.minimal", "pro|pack:lcd.oled"])
        for requirement in all {
            XCTAssertEqual(Requirement(string: requirement.string), requirement)
        }
        XCTAssertNil(Requirement(string: "gold"))
        XCTAssertNil(Requirement(string: "pack:"))
        let decoded = try JSONDecoder().decode([Requirement].self, from: Data(#"["pro","pack:x"]"#.utf8))
        XCTAssertEqual(decoded, [.pro, .pack("x")])
    }

    func testLicenceAndOwnershipAreSeparate() {
        let pro = EntitlementSet(isPro: true)
        let collector = EntitlementSet(isPro: false, ownedPacks: ["keycap.ceramic"])

        // Pro does not hand over a pack sold on its own.
        XCTAssertEqual(pro.access(.pack("keycap.ceramic")), .needsPack("keycap.ceramic"))
        // A pack does not unlock a Pro feature.
        XCTAssertFalse(collector.allows(.widgetSelection))
        XCTAssertEqual(collector.access(.pro), .needsPro)
        XCTAssertTrue(collector.allows(.pack("keycap.ceramic")))

        XCTAssertTrue(pro.allows(.proOrPack("theme.minimal")))
        XCTAssertEqual(EntitlementSet.free.access(.proOrPack("theme.minimal")), .needsProOrPack("theme.minimal"))
        XCTAssertTrue(EntitlementSet.free.allows(.free))
        for feature in ProFeature.allCases {
            XCTAssertTrue(pro.allows(feature))
            XCTAssertFalse(EntitlementSet.free.allows(feature))
        }
    }

    func testResolverKeepsTestValuesOutOfShippingBuilds() {
        let verified = EntitlementSet.free
        let simulated = EntitlementSet(isPro: true, ownedPacks: ["dial.matte-black"])
        XCTAssertEqual(EntitlementResolver.resolve(verified: verified, simulated: nil), .free)
        XCTAssertEqual(EntitlementResolver.resolve(verified: verified, simulated: simulated), simulated)
        // The plan preview is a view of the app, not a purchase.
        XCTAssertEqual(EntitlementResolver.resolve(verified: simulated, simulated: nil, preview: .free), .free)
        let previewPro = EntitlementResolver.resolve(verified: verified, simulated: nil, preview: .pro)
        XCTAssertTrue(previewPro.isPro)
        XCTAssertTrue(previewPro.ownedPacks.isEmpty)
    }

    func testSimulatedRestore() {
        var ledger = SimulatedLedger()
        ledger.buyPro()
        ledger.buy(pack: "sound.soft-pop")
        XCTAssertTrue(ledger.device.isPro)
        ledger.forgetDevice()
        XCTAssertEqual(ledger.device, .free)
        XCTAssertTrue(ledger.restore())
        XCTAssertEqual(ledger.device, EntitlementSet(isPro: true, ownedPacks: ["sound.soft-pop"]))
        XCTAssertFalse(ledger.restore())
        ledger.reset()
        XCTAssertFalse(ledger.restore())
    }

    func testPromptPolicy() {
        var policy = UpgradePromptPolicy()
        XCTAssertTrue(policy.shouldPresent(.keyLimit, intent: .passive))
        XCTAssertFalse(policy.shouldPresent(.keyLimit, intent: .passive))
        XCTAssertFalse(policy.shouldPresent(.proWidget, intent: .passive))
        XCTAssertTrue(policy.shouldPresent(.proWidget, intent: .explicit))
        XCTAssertTrue(policy.shouldPresent(.proWidget, intent: .explicit))
    }
}

final class StoreCatalogTests: XCTestCase {
    func testCatalogIsWellFormed() {
        let catalog = StoreCatalog.standard
        XCTAssertEqual(Set(catalog.items.map(\.id)).count, catalog.items.count)
        XCTAssertEqual(catalog.items(of: .theme).map(\.contentID),
                       ["retro-original", "minimal", "dark-soft-touch", "color-pop-pearl-pink"])
        XCTAssertEqual(catalog.items(of: .keycap).count, 6)
        XCTAssertEqual(catalog.items(of: .lcd).count, 6)
        XCTAssertEqual(catalog.items(of: .dial).count, 4)
        XCTAssertEqual(catalog.items(of: .sound).count, 4)
        for item in catalog.items {
            XCTAssertTrue(item.id.hasPrefix(item.kind.rawValue + "."), item.id)
            if item.availability == .purchase {
                XCTAssertTrue(Pricing.packRangeKRW.contains(item.priceKRW ?? 0), item.id)
                XCTAssertEqual(item.requirement, .pack(item.id))
            } else {
                XCTAssertNil(item.priceKRW, item.id)
            }
        }
        for (kind, id) in DesignSelection.defaults {
            XCTAssertEqual(catalog.item(id: id)?.kind, kind)
            XCTAssertEqual(catalog.item(id: id)?.availability, .included)
        }
        XCTAssertEqual(catalog.requirement(forTheme: "retro-original"), .free)
        XCTAssertEqual(catalog.requirement(forTheme: "not-listed"), .pro)
        XCTAssertEqual(Pricing.won(24_900), "₩24,900")
        XCTAssertEqual(Pricing.won(900), "₩900")
    }

    func testSelectionFallsBackWithoutLosingTheChoice() throws {
        var selection = DesignSelection()
        XCTAssertEqual(selection.themeID, "retro-original")
        selection.themeID = "minimal"
        selection.chosen[.dial] = "dial.matte-black"

        XCTAssertEqual(selection.effectiveThemeID(checker: EntitlementSet.free), "retro-original")
        XCTAssertEqual(selection.effectiveThemeID(checker: EntitlementSet(isPro: true)), "minimal")
        // Pro alone does not apply a pack sold on its own.
        XCTAssertEqual(selection.effectiveItem(.dial, checker: EntitlementSet(isPro: true))?.id, "dial.brushed-metal")
        XCTAssertEqual(selection.effectiveItem(.dial, checker: EntitlementSet(ownedPacks: ["dial.matte-black"]))?.id,
                       "dial.matte-black")
        XCTAssertEqual(selection.chosenItemID(.dial), "dial.matte-black")

        let copy = try JSONDecoder().decode(DesignSelection.self, from: JSONEncoder().encode(selection))
        XCTAssertEqual(copy, selection)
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
