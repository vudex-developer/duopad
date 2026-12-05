import SwiftUI
import AppKit
import ApplicationServices
import DuoPadKit

@MainActor
final class CompanionModel: ObservableObject {
    @Published private(set) var connectedDevices: [String] = []
    @Published private(set) var pairing: PairingInfo?
    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    @Published var deck: BoundDeck {
        didSet {
            guard deck != oldValue else { return }
            DeckStore.save(deck)
            server.broadcast(.deck(deck.face))
        }
    }

    private let server: PadServer
    private let runner = ActionRunner()
    private let status = StatusMonitor()
    private var permissionTimer: Timer?

    init() {
        deck = DeckStore.load()
        server = PadServer(secret: SecretStore.loadOrCreate())

        server.onDevicesChanged = { [weak self] names in self?.connectedDevices = names }
        server.onReady = { [weak self] port in self?.updatePairing(port: port) }
        server.onAuthenticated = { [weak self] session in
            guard let self else { return }
            #if DEBUG
            debugLog("[DuoPad] authenticated: \(session.deviceName), sending deck and tiles")
            #endif
            session.send(.deck(self.currentDeckFace()))
            session.send(.tiles(self.status.snapshot()))
        }
        server.onMessage = { [weak self] message in self?.handle(message) }
        status.onChange = { [weak self] tiles in self?.server.broadcast(.tiles(tiles)) }

        server.start()
        status.start()

        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.accessibilityGranted = AXIsProcessTrusted() }
        }
    }

    private func currentDeckFace() -> PadDeck {
        var face = deck.face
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
            guard let action = deck.action(forKey: press.keyID) else { return }
            if case .timer(let command) = action {
                // Holding a timer key always resets it.
                status.timer(press.held == true ? .reset : command)
            } else {
                runner.run(action)
            }
        case .dialChange(let change):
            if change.dialID == DefaultDeck.volumeDialID { runner.setVolume(change.value) }
        case .tileAction(let action):
            status.timer(action.timer)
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
