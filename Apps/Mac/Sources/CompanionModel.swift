import SwiftUI
import AppKit
import ApplicationServices
import DuoPadKit

@MainActor
final class CompanionModel: ObservableObject {
    @Published private(set) var connectedDevices: [String] = []
    @Published private(set) var pairing: PairingInfo?
    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    /// Whether the audio meter is measuring, for the pairing window.
    @Published private(set) var meterState = AudioMeter.State.off
    @Published var deck: BoundDeck {
        didSet {
            guard deck != oldValue else { return }
            // The free plan covers a set number of user-defined keys. An
            // edit that would add one more is undone and explained.
            guard CustomKeys.permits(deck, replacing: oldValue, limit: customKeyLimit) else {
                deck = oldValue
                keyLimitReached = true
                return
            }
            DeckStore.save(deck)
            broadcastDeck()
        }
    }
    /// What the phone last reported. The licence is bought and checked on
    /// the phone; the Mac only applies the key limit that goes with it.
    @Published private(set) var phoneIsPro = UserDefaults.standard.bool(forKey: "phoneIsPro")
    /// Set when an edit was refused because of the free plan's key limit.
    @Published var keyLimitReached = false

    /// nil means no limit.
    var customKeyLimit: Int? { phoneIsPro ? nil : FreeLimits.customKeys }
    var customKeyCount: Int { CustomKeys.count(in: deck) }
    var canAddCustomKey: Bool { CustomKeys.canAdd(to: deck, limit: customKeyLimit) }
    private var lockedKeyIDs: Set<String> { CustomKeys.lockedIDs(in: deck, limit: customKeyLimit) }

    private let keyIcons = KeyIconProvider()
    /// Key pictures already sent to the connected phones.
    private var sentPictureIDs: Set<String> = []
    private let server: PadServer
    private let runner = ActionRunner()
    private let status = StatusMonitor()
    private let meter = AudioMeter()
    /// When the level was last above zero, to stop sending during silence.
    private var lastSound = Date.distantPast
    private var sendingLevels = false
    #if DEBUG
    private var levelLogCount = 0
    #endif
    private var permissionTimer: Timer?

    init() {
        deck = DeckStore.load()
        server = PadServer(secret: SecretStore.loadOrCreate())

        server.onDevicesChanged = { [weak self] names in
            guard let self else { return }
            self.connectedDevices = names
            // Sound is measured only while a phone is there to show it.
            if names.isEmpty { self.meter.stop() } else { self.meter.start() }
        }
        meter.onState = { [weak self] state in
            guard let self else { return }
            self.meterState = state
            // The tap is gone: leave the phone's meter at rest.
            if state == .idle || state == .off, self.sendingLevels {
                self.sendingLevels = false
                self.server.broadcast(.levels(AudioLevels(level: 0, bands: Array(repeating: 0, count: SpectrumAnalyzer.defaultBandCount))))
                #if DEBUG
                debugLog("[DuoPad] levels: tap removed, paused")
                #endif
            }
        }
        meter.onLevels = { [weak self] levels in self?.relay(levels) }
        server.onReady = { [weak self] port in self?.updatePairing(port: port) }
        // A website icon arrived: send the deck again so the key shows it.
        keyIcons.onChange = { [weak self] in self?.broadcastDeck() }
        keyIcons.stillWanted = { [weak self] host in
            guard let self else { return false }
            return self.deck.pages.contains { page in
                page.bindings.contains { binding in
                    if case .openURL(let string) = binding.action {
                        return URL(string: string)?.host()?.lowercased() == host
                    }
                    return false
                }
            }
        }
        server.onAuthenticated = { [weak self] session in
            guard let self else { return }
            #if DEBUG
            debugLog("[DuoPad] authenticated: \(session.deviceName), sending deck and tiles")
            #endif
            let face = self.currentDeckFace()
            let pictures = self.pictures(in: face)
            if !pictures.isEmpty { session.send(.icons(.init(icons: pictures))) }
            session.send(.deck(face))
            session.send(.tiles(self.status.snapshot()))
        }
        server.onMessage = { [weak self] message in self?.handle(message) }
        status.onChange = { [weak self] tiles in self?.server.broadcast(.tiles(tiles)) }

        status.readMuted = { ActionRunner.readMuted() }
        status.readVolume = { ActionRunner.readVolume() }
        server.start()
        status.start()

        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.accessibilityGranted = AXIsProcessTrusted() }
        }
    }

    /// Sends levels while there is sound. After about a second of silence
    /// it sends one silent message and then nothing until sound returns.
    private func relay(_ levels: AudioLevels) {
        let now = Date()
        if levels.level > 0 {
            lastSound = now
            sendingLevels = true
        } else if sendingLevels, now.timeIntervalSince(lastSound) > 1 {
            sendingLevels = false
            server.broadcast(.levels(AudioLevels(level: 0, bands: levels.bands.map { _ in 0 })))
            #if DEBUG
            debugLog("[DuoPad] levels: silence, paused")
            #endif
            return
        }
        guard sendingLevels else { return }
        server.broadcast(.levels(levels))
        #if DEBUG
        levelLogCount += 1
        if levelLogCount % 10 == 0 {
            let peak = levels.bands.indices.max { levels.bands[$0] < levels.bands[$1] } ?? 0
            let hz = Int(SpectrumAnalyzer.centers(bandCount: max(1, levels.bands.count))[peak])
            debugLog(String(format: "[DuoPad] levels: %.2f peak band %d (%d Hz)", levels.level, peak, hz))
        }
        #endif
    }

    func openAudioSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Sends the deck to every phone, with any key pictures they have not
    /// had yet first.
    private func broadcastDeck() {
        let face = currentDeckFace()
        let fresh = pictures(in: face).filter { !sentPictureIDs.contains($0.key) }
        if !fresh.isEmpty {
            server.broadcast(.icons(.init(icons: fresh)))
            sentPictureIDs.formUnion(fresh.keys)
        }
        server.broadcast(.deck(face))
    }

    private func pictures(in face: PadDeck) -> [String: Data] {
        var found: [String: Data] = [:]
        for page in face.pages {
            for key in page.keys {
                if let id = key.image, let png = keyIcons.png(for: id) { found[id] = png }
            }
        }
        return found
    }

    private func currentDeckFace() -> PadDeck {
        var face = deck.face(locking: lockedKeyIDs)
        // The app's or the website's own icon on keys that open one.
        for p in face.pages.indices {
            for k in face.pages[p].keys.indices where face.pages[p].keys[k].locked != true {
                if let action = deck.action(forKey: face.pages[p].keys[k].id) {
                    face.pages[p].keys[k].image = keyIcons.imageID(for: action)
                }
            }
        }
        if let index = face.dials.firstIndex(where: { $0.id == DefaultDeck.volumeDialID }),
           let volume = runner.currentVolume() {
            face.dials[index].value = volume
        }
        return face
    }

    private func handle(_ message: PadMessage) {
        switch message {
        case .keyPress(let press):
            #if DEBUG
            debugLog("[DuoPad] key press: \(press.keyID)")
            #endif
            guard !lockedKeyIDs.contains(press.keyID),
                  let action = deck.action(forKey: press.keyID) else {
                server.broadcast(.keyResult(.init(keyID: press.keyID, ok: false)))
                return
            }
            var ok = true
            if case .timer(let command) = action {
                // Holding a timer key always resets it.
                status.timer(press.held == true ? .reset : command)
            } else {
                ok = runner.run(action)
                if case .media(let command) = action, ok {
                    // Show the new play and mute state on the keys at once.
                    status.refreshSoon()

                }
            }
            // Tells the phone how it went, so the key can show it.
            server.broadcast(.keyResult(.init(keyID: press.keyID, ok: ok)))
        case .dialChange(let change):
            if change.dialID == DefaultDeck.volumeDialID {
                runner.setVolume(change.value)
                status.refreshSoon()
            }
        case .tileAction(let action):
            status.timer(action.timer)
        case .plan(let report):
            guard report.isPro != phoneIsPro else { return }
            phoneIsPro = report.isPro
            UserDefaults.standard.set(report.isPro, forKey: "phoneIsPro")
            if report.isPro { keyLimitReached = false }
            // Locked keys change with the plan.
            broadcastDeck()
        default:
            break
        }
    }

    private func updatePairing(port: Int) {
        let name = Host.current().localizedName ?? "Mac"
        var host = ProcessInfo.processInfo.hostName
        if !host.contains(".") { host += ".local" }
        pairing = PairingInfo(serviceName: server.serviceName, host: host, port: port,
                              secret: server.secret, desktopName: name)
        #if DEBUG
        // Lets a simulator be paired from the command line: xcrun simctl openurl booted <url>
        if let pairing { debugLog("[DuoPad] pairing url: \(pairing.url.absoluteString)") }
        #endif
    }

    /// Makes a new secret. Every paired phone has to scan the new code.
    func resetPairing() {
        pairing = nil
        server.replaceSecret(SecretStore.regenerate())
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
}

#if DEBUG
/// Unbuffered, so the lines show up when stderr is redirected to a file.
private func debugLog(_ line: String) {
    FileHandle.standardError.write(Data((line + "\n").utf8))
}
#endif
