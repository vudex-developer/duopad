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
        // The action id "keyboard.shortcut" is a name and may be there; the
        // action itself, keyed "shortcut", may not.
        XCTAssertFalse(text.contains("\"shortcut\""))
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
                XCTAssertTrue(Pricing.packRangeUSDCents.contains(item.priceUSDCents ?? 0), item.id)
                XCTAssertEqual(item.requirement, .pack(item.id))
            } else {
                XCTAssertNil(item.priceUSDCents, item.id)
            }
        }
        for (kind, id) in DesignSelection.defaults {
            XCTAssertEqual(catalog.item(id: id)?.kind, kind)
            XCTAssertEqual(catalog.item(id: id)?.availability, .included)
        }
        XCTAssertEqual(catalog.requirement(forTheme: "retro-original"), .free)
        XCTAssertEqual(catalog.requirement(forTheme: "not-listed"), .pro)
        XCTAssertEqual(Pricing.usd(cents: 499), "$4.99")
        XCTAssertEqual(Pricing.usd(cents: 205), "$2.05")
        XCTAssertEqual(StoreCatalog.standard.item(id: "lcd.oled")?.priceUSDCents, 299)
        XCTAssertEqual(StoreCatalog.standard.item(id: "dial.matte-black")?.priceUSDCents, 199)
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

final class ThemeTests: XCTestCase {
    func testCatalogueHasTheFourThemesInOrder() {
        XCTAssertEqual(ThemeRegistry.catalogue.themes.map(\.themeId),
                       ["retro-original", "minimal", "dark-soft-touch", "color-pop-pearl-pink"])
        XCTAssertEqual(ThemeRegistry.catalogue.theme(ThemeID.retroOriginal)?.requiredEntitlement, "free")
    }

    func testColorPopAddsNoLight() {
        let policy = ThemeRegistry.catalogue.theme(ThemeID.colorPopPearlPink)!.lightingPolicy
        XCTAssertFalse(policy.edgeGlow || policy.keycapGlow || policy.dialGlow || policy.sliderGlow
                       || policy.pressGlow || policy.bloom)
        XCTAssertTrue(policy.materialHighlight && policy.contactShadow)
        XCTAssertEqual(policy.statusIndicator, "flat-dot")
    }

    func testManifestDecodesThePlanExampleAndFillsDefaults() throws {
        let json = """
        {"themeId":"color-pop-pearl-pink","lightingPolicy":{"themeId":"color-pop-pearl-pink","edgeGlow":false,
         "pressGlow":false,"bloom":false,"materialHighlight":true,"contactShadow":true,"statusIndicator":"flat-dot"},
         "palette":{"accent":"#EA83BB"},"futureField":1}
        """
        let theme = try ThemeRegistry.decode(Data(json.utf8))
        XCTAssertEqual(theme.themeName, "color-pop-pearl-pink")
        XCTAssertEqual(theme.supportedModes, DeckMode.allCases)
        XCTAssertEqual(theme.assetManifest.layout, "layout")
        XCTAssertEqual(theme.assetManifest.capArt(slotTone: "mint", emphasis: "go"), "go")
        XCTAssertEqual(theme.colour(.accent), "#EA83BB")
        XCTAssertEqual(theme.colour(.legend), ThemePaletteKey.legend.fallback)
        XCTAssertEqual(theme.requiredEntitlement, "free")
        let again = try ThemeRegistry.decode(try JSONEncoder().encode(theme))
        XCTAssertEqual(again, theme)
    }

    func testRegistryReplacesAndResolves() {
        var registry = ThemeRegistry.catalogue
        registry.register(ThemeManifest(themeId: ThemeID.minimal, themeName: "Minimal 2"))
        XCTAssertEqual(registry.themes.count, 4)
        XCTAssertEqual(registry.theme(ThemeID.minimal)?.themeName, "Minimal 2")
        XCTAssertEqual(registry.resolve("no-such-theme")?.themeId, ThemeID.fallback)
        XCTAssertEqual(registry.resolve(nil)?.themeId, ThemeID.fallback)
        XCTAssertEqual(registry.resolve(ThemeID.darkSoftTouch)?.themeId, ThemeID.darkSoftTouch)
        XCTAssertNil(ThemeRegistry().resolve("x"))
    }
}

final class ActionTests: XCTestCase {
    func testActionIDsForTheDefaultDeck() {
        let ids = DefaultDeck.mac.actionIDs
        XCTAssertEqual(ids["k.playpause"], "media.playPause")
        XCTAssertEqual(ids["k.mute"], "system.mute")
        XCTAssertEqual(ids["k.copy"], "keyboard.copy")
        XCTAssertEqual(ids["k.redo"], "keyboard.redo")
        XCTAssertEqual(ids["k.lock"], "system.lock")
        XCTAssertEqual(ids["k.spotlight"], "keyboard.shortcut")
        XCTAssertEqual(ids["k.safari"], "app.launch")
        XCTAssertEqual(ids["k.timer"], "timer.toggle")
        XCTAssertEqual(ids["m.timerreset"], "timer.reset")
        XCTAssertNil(KeyAction.none.actionID)
        for id in Set(ids.values) {
            XCTAssertNotNil(ActionRegistry.standard.descriptor(for: id), id)
        }
    }

    func testFaceCarriesActionNamesButNoActions() throws {
        let face = DefaultDeck.mac.face
        XCTAssertEqual(face.actionIDs?["k.safari"], "app.launch")
        let text = String(data: try JSONEncoder().encode(face), encoding: .utf8)!
        XCTAssertFalse(text.contains("com.apple.Safari"))
        XCTAssertFalse(text.contains("bundleID"))
        // A deck from an older desktop has no action ids and still decodes.
        let old = try JSONDecoder().decode(PadDeck.self, from: Data(#"{"name":"A","pages":[],"dials":[]}"#.utf8))
        XCTAssertNil(old.actionIDs)
    }

    func testToggleState() {
        XCTAssertEqual(ActionRegistry.standard.descriptors.filter(\.isToggle).map(\.id).sorted(),
                       ["camera.toggle", "focus.toggle", "media.playPause", "obs.record", "system.mute", "timer.toggle"])
        var state = ControllerState()
        XCTAssertNil(state.isActive(actionID: ActionID.mute))
        XCTAssertEqual(state.isActive(actionID: ActionID.playPause), false)
        state.playing = true
        state.muted = true
        XCTAssertEqual(state.isActive(actionID: ActionID.playPause), true)
        XCTAssertEqual(state.isActive(actionID: ActionID.mute), true)
        XCTAssertNil(state.isActive(actionID: ActionID.copy))
    }

    func testKeyResultRoundTrip() throws {
        let message = PadMessage.keyResult(.init(keyID: "k.copy", ok: false))
        XCTAssertEqual(try PadCodec.decode(try PadCodec.encode(message)), message)
    }

    func testIconsRoundTrip() throws {
        let message = PadMessage.icons(.init(icons: ["abc123": Data([0x89, 0x50, 0x4E, 0x47])]))
        XCTAssertEqual(try PadCodec.decode(try PadCodec.encode(message)), message)
    }

    func testKeyImageIsOptional() throws {
        let key = PadKey(id: "k1", title: "Notes", symbol: "note", image: "abc123")
        let deck = PadDeck(name: "d", pages: [PadPage(id: "p", title: "P", keys: [key])])
        let back = try PadCodec.decode(try PadCodec.encode(.deck(deck)))
        XCTAssertEqual(back, .deck(deck))
        // A deck from an older desktop has no image field.
        let old = try JSONDecoder().decode(PadKey.self, from: Data("{\"id\":\"k\",\"title\":\"T\",\"symbol\":\"s\",\"tint\":\"#000000\"}".utf8))
        XCTAssertNil(old.image)
    }

    func testActionLog() {
        var log = ActionLog(capacity: 3)
        for index in 0..<5 { log.record(keyID: "k\(index)", actionID: nil, outcome: .sent) }
        XCTAssertEqual(log.events.map(\.keyID), ["k2", "k3", "k4"])
        log.record(keyID: "k3", actionID: "keyboard.copy", outcome: .sent)
        log.resolve(keyID: "k3", ok: false)
        XCTAssertEqual(log.events.last?.outcome, .failure)
        XCTAssertEqual(log.events.first { $0.keyID == "k3" }?.outcome, .sent)
        log.resolve(keyID: "missing", ok: true)
        XCTAssertEqual(Set(log.events.map(\.id)).count, 3)
    }

    func testPreferencesSurviveMissingAndBadFields() {
        XCTAssertEqual(Preferences.decode(nil), Preferences())
        XCTAssertEqual(Preferences.decode(Data("junk".utf8)), Preferences())
        let partial = Preferences.decode(Data(#"{"soundEnabled":false,"soundVolume":7}"#.utf8))
        XCTAssertFalse(partial.soundEnabled)
        XCTAssertEqual(partial.soundVolume, 1)
        XCTAssertTrue(partial.hapticEnabled)
        var prefs = Preferences()
        prefs.currentPageID = "page.meeting"
        XCTAssertEqual(Preferences.decode(prefs.encoded()), prefs)
    }
}

final class CapToneTests: XCTestCase {
    func testThemeWithoutTonesFollowsTheKey() {
        let assets = ThemeAssets()
        XCTAssertEqual(assets.capArt(slotTone: "accent", emphasis: nil), "plain")
        XCTAssertEqual(assets.capArt(slotTone: nil, emphasis: "go"), "go")
    }

    func testThemeWithTonesFollowsThePosition() {
        let assets = ThemeAssets(capTones: ["pink", "mint", "white"], capAliases: ["plain": "white", "go": "mint"])
        XCTAssertEqual(assets.capArt(slotTone: "pink", emphasis: "go"), "pink")
        // A position with no tone, or one the theme has no sprite for,
        // falls back to the key, through the aliases.
        XCTAssertEqual(assets.capArt(slotTone: nil, emphasis: nil), "white")
        XCTAssertEqual(assets.capArt(slotTone: "teal", emphasis: "go"), "mint")
        XCTAssertEqual(assets.capArt(slotTone: nil, emphasis: "accent"), "accent")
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

final class PricingPolicyTests: XCTestCase {
    private let day: TimeInterval = 86_400
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func d(_ text: String) -> Decimal { Decimal(string: text)! }

    private func policy(end: Date?) -> PricingPolicy {
        PricingPolicy(launchEndsAt: end,
                      launchPrices: [
                          "USA": .init(amount: "19.99", currency: "USD"),
                          "KOR": .init(amount: "29000", currency: "KRW"),
                      ],
                      regularPrices: [
                          "USA": .init(amount: "29.99", currency: "USD"),
                          "KOR": .init(amount: "44000", currency: "KRW"),
                      ])
    }

    func testOfferQuotesTheBuyersOwnCurrency() {
        let end = now.addingTimeInterval(10 * day)
        let p = policy(end: end)
        XCTAssertEqual(p.launchOffer(storefront: "USA", price: d("19.99"), currency: "USD", now: now),
                       LaunchOffer(endsAt: end, priceAfter: d("29.99")))
        XCTAssertEqual(p.launchOffer(storefront: "KOR", price: d("29000"), currency: "KRW", now: now),
                       LaunchOffer(endsAt: end, priceAfter: d("44000")))
    }

    func testOnlyThePriceWhenTheOfferCannotBeChecked() {
        let p = policy(end: now.addingTimeInterval(10 * day))
        // No prices listed for the storefront: never judged from US dollars.
        XCTAssertNil(p.launchOffer(storefront: "JPN", price: d("3000"), currency: "JPY", now: now))
        // Storefront unknown.
        XCTAssertNil(p.launchOffer(storefront: nil, price: d("19.99"), currency: "USD", now: now))
        // Listed in another currency.
        XCTAssertNil(p.launchOffer(storefront: "USA", price: d("19.99"), currency: "CAD", now: now))
        // The App Store price is not the listed launch price.
        XCTAssertNil(p.launchOffer(storefront: "USA", price: d("17.99"), currency: "USD", now: now))
        XCTAssertNil(p.launchOffer(storefront: "KOR", price: d("27000"), currency: "KRW", now: now))
        // A regular price without a launch price, or the other way round.
        var onlyRegular = p
        onlyRegular.launchPrices = [:]
        XCTAssertNil(onlyRegular.launchOffer(storefront: "USA", price: d("19.99"), currency: "USD", now: now))
        var onlyLaunch = p
        onlyLaunch.regularPrices = [:]
        XCTAssertNil(onlyLaunch.launchOffer(storefront: "USA", price: d("19.99"), currency: "USD", now: now))
        // A listed launch price that is not below the regular one.
        var upside = p
        upside.launchPrices["USA"] = .init(amount: "29.99", currency: "USD")
        XCTAssertNil(upside.launchOffer(storefront: "USA", price: d("29.99"), currency: "USD", now: now))
        XCTAssertNil(PricingPolicy.none.launchOffer(storefront: "USA", price: d("19.99"), currency: "USD", now: now))
    }

    func testOfferEndsWithoutAnUpdate() {
        let end = now.addingTimeInterval(10 * day)
        let p = policy(end: end)
        // The date passes: gone everywhere.
        for (store, price, currency) in [("USA", "19.99", "USD"), ("KOR", "29000", "KRW")] {
            XCTAssertNil(p.launchOffer(storefront: store, price: d(price), currency: currency,
                                       now: end.addingTimeInterval(1)))
        }
        // The App Store price changes early: gone there at once.
        XCTAssertNil(p.launchOffer(storefront: "USA", price: d("29.99"), currency: "USD", now: now))
        XCTAssertNil(p.launchOffer(storefront: "KOR", price: d("44000"), currency: "KRW", now: now))
    }

    func testThirtyDaysFromTheStartByDefault() {
        var p = policy(end: nil)
        p.launchStartsAt = now
        p.launchDays = 30
        XCTAssertEqual(p.launchEnd, now.addingTimeInterval(30 * day))
        XCTAssertEqual(p.launchOffer(storefront: "USA", price: d("19.99"), currency: "USD",
                                     now: now.addingTimeInterval(29 * day)),
                       LaunchOffer(endsAt: now.addingTimeInterval(30 * day), priceAfter: d("29.99")))
        XCTAssertNil(p.launchOffer(storefront: "USA", price: d("19.99"), currency: "USD",
                                   now: now.addingTimeInterval(30 * day)))
        // A written end date wins over the day count.
        p.launchEndsAt = now.addingTimeInterval(5 * day)
        XCTAssertEqual(p.launchEnd, now.addingTimeInterval(5 * day))
    }

    func testNoDateYetStillEndsWithTheAppStorePrice() {
        // Before the release date is known: no date is shown, and the note
        // goes when the App Store price leaves the launch price.
        let open = policy(end: nil)
        XCTAssertNil(open.launchEnd)
        XCTAssertEqual(open.launchOffer(storefront: "USA", price: d("19.99"), currency: "USD", now: now),
                       LaunchOffer(endsAt: nil, priceAfter: d("29.99")))
        XCTAssertNil(open.launchOffer(storefront: "USA", price: d("29.99"), currency: "USD", now: now))
    }

    func testNotBeforeTheStart() {
        var p = policy(end: now.addingTimeInterval(10 * day))
        p.launchStartsAt = now.addingTimeInterval(day)
        XCTAssertNil(p.launchOffer(storefront: "USA", price: d("19.99"), currency: "USD", now: now))
    }

    func testFileFormat() throws {
        let text = ##"{"version":1,"launchEndsAt":"2027-02-01T00:00:00Z","regularPrices":{"USA":{"amount":"29.99","currency":"USD"}}}"##
        let p = try XCTUnwrap(PricingPolicy.decode(Data(text.utf8)))
        XCTAssertNil(p.launchStartsAt)
        XCTAssertNil(p.launchDays)
        XCTAssertEqual(p.launchPrices, [:])
        XCTAssertEqual(p.regularPrices["USA"]?.decimal, d("29.99"))
        XCTAssertEqual(PricingPolicy.decode(try XCTUnwrap(p.encoded())), p)
        XCTAssertNil(PricingPolicy.decode(Data("not json".utf8)))
    }

    func testBundledFileIsValid() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Apps/iOS/Resources/Store/pricing_policy.json")
        let p = try XCTUnwrap(PricingPolicy.decode(try Data(contentsOf: url)))
        XCTAssertEqual(p.launchDays, 30)
        XCTAssertEqual(p.launchPrices["USA"], .init(amount: "19.99", currency: "USD"))
        XCTAssertEqual(p.regularPrices["USA"], .init(amount: "29.99", currency: "USD"))
        for (store, price) in p.regularPrices.merging(p.launchPrices, uniquingKeysWith: { a, _ in a }) {
            XCTAssertEqual(store.count, 3, store)
            XCTAssertNotNil(price.decimal, store)
        }
        // Every storefront with a launch price also has the price after it.
        for (store, launch) in p.launchPrices {
            let regular = try XCTUnwrap(p.regularPrices[store], store)
            XCTAssertEqual(launch.currency, regular.currency, store)
            XCTAssertLessThan(try XCTUnwrap(launch.decimal), try XCTUnwrap(regular.decimal), store)
        }
    }

    // MARK: Mute state

    func testTilesFromAnOlderDesktopDecodeWithoutMute() throws {
        let json = #"{"timer":{"elapsed":0,"isRunning":false}}"#
        let tiles = try JSONDecoder().decode(TileState.self, from: Data(json.utf8))
        XCTAssertNil(tiles.muted)
        XCTAssertNil(tiles.volume)
    }

    func testVolumeTravelsWithTheTiles() throws {
        let data = try JSONEncoder().encode(PadMessage.tiles(TileState(volume: 0.28)))
        guard case .tiles(let got) = try JSONDecoder().decode(PadMessage.self, from: data) else {
            return XCTFail("not tiles")
        }
        XCTAssertEqual(got.volume, 0.28)
    }

    func testMuteStateTravelsWithTheTilesAndLightsTheKey() throws {
        let sent = TileState(muted: true)
        let data = try JSONEncoder().encode(PadMessage.tiles(sent))
        guard case .tiles(let got) = try JSONDecoder().decode(PadMessage.self, from: data) else {
            return XCTFail("not tiles")
        }
        XCTAssertEqual(got.muted, true)
        XCTAssertEqual(KeyFunctionState.derive(actionID: ActionID.mute, muted: got.muted), .active)
        XCTAssertEqual(KeyFunctionState.derive(actionID: ActionID.mute, muted: nil), .idle)
    }
}
