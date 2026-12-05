import SwiftUI
import UIKit
import DuoPadKit

@MainActor
final class AppModel: ObservableObject {
    enum Mode: Equatable {
        case unpaired
        case demo
        case paired(PairingInfo)
    }

    @Published private(set) var mode: Mode
    @Published private(set) var connection: PadClient.State = .idle
    @Published private(set) var deck: PadDeck = .empty
    @Published private(set) var tiles = TileState()
    /// When the current timer tile arrived, so the phone can keep counting locally.
    @Published private(set) var tilesReceivedAt = Date()
    @Published var lastPressedKeyID: String?

    let store = ProStore()
    @Published private(set) var ownsPro = false

    /// The demo shows the full Pro experience so people can try it before buying.
    var plan: PlanLimits { PlanLimits(isPro: ownsPro || mode == .demo) }

    private var client: PadClient?
    private var demoWatch = Stopwatch()

    init() {
        if let info = PairingStore.load() {
            mode = .paired(info)
            connect(info)
        } else {
            mode = .unpaired
        }
        store.$isPro.assign(to: &$ownsPro)
        #if DEBUG
        // Pairs a simulator without the system "open in DuoPad?" prompt:
        // SIMCTL_CHILD_DUOPAD_PAIRING_URL=<url> xcrun simctl launch booted app.duopad.ios
        if let string = ProcessInfo.processInfo.environment["DUOPAD_PAIRING_URL"],
           let info = PairingInfo(string: string) {
            pair(with: info)
        }
        #endif
    }

    // MARK: Pairing

    func pair(with info: PairingInfo) {
        PairingStore.save(info)
        mode = .paired(info)
        connect(info)
    }

    func unpair() {
        client?.stop()
        client = nil
        PairingStore.clear()
        deck = .empty
        tiles = TileState()
        connection = .idle
        mode = .unpaired
    }

    func startDemo() {
        client?.stop()
        client = nil
        demoWatch = Stopwatch()
        deck = DefaultDeck.mac.face
        tiles = DefaultDeck.demoTiles
        tilesReceivedAt = Date()
        mode = .demo
    }

    func leaveDemo() {
        deck = .empty
        mode = .unpaired
    }

    private func connect(_ info: PairingInfo) {
        client?.stop()
        let client = PadClient(info: info, deviceID: DeviceIdentity.id, deviceName: UIDevice.current.name)
        client.onState = { [weak self] state in
            #if DEBUG
            NSLog("[DuoPad] connection state: %@", String(describing: state))
            #endif
            self?.connection = state
        }
        client.onMessage = { [weak self] message in self?.handle(message) }
        self.client = client
        client.start()
    }

    private func handle(_ message: PadMessage) {
        switch message {
        case .deck(let deck):
            #if DEBUG
            NSLog("[DuoPad] deck received: %d pages, %d dials", deck.pages.count, deck.dials.count)
            #endif
            self.deck = deck
        case .tiles(let tiles):
            self.tiles = tiles
            self.tilesReceivedAt = Date()
        default:
            break
        }
    }

    // MARK: Input

    func press(_ key: PadKey) {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        lastPressedKeyID = key.id
        if mode == .demo {
            if let action = DefaultDeck.mac.action(forKey: key.id), case .timer(let command) = action {
                demoTimer(command)
            }
            return
        }
        client?.send(.keyPress(.init(keyID: key.id)))
    }

    func setDial(_ dial: PadDial, to value: Double) {
        if let index = deck.dials.firstIndex(where: { $0.id == dial.id }) {
            deck.dials[index].value = value
        }
        guard mode != .demo else { return }
        client?.send(.dialChange(.init(dialID: dial.id, value: value)))
    }

    func timer(_ command: TimerCommand) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if mode == .demo {
            demoTimer(command)
        } else {
            client?.send(.tileAction(.init(timer: command)))
        }
    }

    private func demoTimer(_ command: TimerCommand) {
        let now = Date().timeIntervalSinceReferenceDate
        demoWatch.apply(command, at: now)
        tiles.timer = demoWatch.tile(at: now)
        tilesReceivedAt = Date()
    }

    /// Seconds to show on the timer tile right now.
    func timerSeconds(at date: Date) -> Double {
        tiles.timer.elapsed + (tiles.timer.isRunning ? max(0, date.timeIntervalSince(tilesReceivedAt)) : 0)
    }
}

enum DeviceIdentity {
    static var id: String {
        let key = "deviceID"
        if let existing = UserDefaults.standard.string(forKey: key) { return existing }
        let fresh = UUID().uuidString
        UserDefaults.standard.set(fresh, forKey: key)
        return fresh
    }
}
