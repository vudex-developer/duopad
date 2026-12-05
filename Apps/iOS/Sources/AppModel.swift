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
    /// Live audio levels from the Mac, for the meter and the LCD bars.
    let levelFeed = LevelFeed()
    /// What the LCDs show: widgets, their data and the user's widget settings.
    let widgets = WidgetEngine()
    @Published private(set) var ownsPro = false

    /// The user's settings, kept across launches, themes and screen modes.
    @Published var prefs = Preferences.decode(UserDefaults.standard.data(forKey: Preferences.storageKey)) {
        didSet {
            guard prefs != oldValue else { return }
            UserDefaults.standard.set(prefs.encoded(), forKey: Preferences.storageKey)
        }
    }
    /// Recent key presses and how they went. A debugging aid.
    @Published private(set) var actionLog = ActionLog()
    /// The screen mode on show. PadView keeps it current; it is not
    /// published, because nothing redraws from it.
    var activeMode: DeckMode?

    /// The demo shows the full Pro experience so people can try it before buying.
    var plan: PlanLimits {
        #if DEBUG
        if planPreview == "free" { return PlanLimits(isPro: false) }
        if planPreview == "pro" { return PlanLimits(isPro: true) }
        #endif
        return PlanLimits(isPro: ownsPro || mode == .demo)
    }

    #if DEBUG
    /// "", "free" or "pro". Lets a development build show either plan.
    @Published var planPreview = UserDefaults.standard.string(forKey: "planPreview") ?? "" {
        didSet { UserDefaults.standard.set(planPreview, forKey: "planPreview") }
    }
    #endif

    private var client: PadClient?
    private var pendingDial: (String, Double)?
    private var dialFlush: Task<Void, Never>?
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
        levelFeed.stopDemo()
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
        levelFeed.startDemo()
    }

    func leaveDemo() {
        levelFeed.stopDemo()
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
        case .levels(let levels):
            levelFeed.push(levels)
        case .keyResult(let result):
            noteKeyResult(keyID: result.keyID, ok: result.ok)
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
        log(key)
        if mode == .demo {
            if let action = DefaultDeck.mac.action(forKey: key.id), case .timer(let command) = action {
                demoTimer(command)
            }
            return
        }
        client?.send(.keyPress(.init(keyID: key.id)))
    }

    private func log(_ key: PadKey) {
        let outcome: ActionEvent.Outcome = mode == .demo ? .demo : (isLinked ? .sent : .offline)
        actionLog.record(keyID: key.id, actionID: deck.actionIDs?[key.id], outcome: outcome)
    }

    /// The desktop's answer to a key press.
    func noteKeyResult(keyID: String, ok: Bool) {
        actionLog.resolve(keyID: keyID, ok: ok)
    }

    /// A key held down. Timer keys reset on a hold; the Mac decides, as
    /// with every key. Other keys act as if tapped.
    func hold(_ key: PadKey) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        lastPressedKeyID = key.id
        log(key)
        if mode == .demo {
            if let action = DefaultDeck.mac.action(forKey: key.id), case .timer = action {
                demoTimer(.reset)
            }
            return
        }
        client?.send(.keyPress(.init(keyID: key.id, held: true)))
    }

    func setDial(_ dial: PadDial, to value: Double) {
        if let index = deck.dials.firstIndex(where: { $0.id == dial.id }) {
            deck.dials[index].value = value
        }
        guard mode != .demo else { return }
        // A dragged dial changes many times a second. Send at most every
        // 80 ms, and always send the value the drag ended on.
        pendingDial = (dial.id, value)
        guard dialFlush == nil else { return }
        dialFlush = Task { @MainActor [weak self] in
            while let self, let (id, latest) = self.pendingDial {
                self.pendingDial = nil
                self.client?.send(.dialChange(.init(dialID: id, value: latest)))
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
            self?.dialFlush = nil
        }
    }

    /// The volume dial, if the deck has one.
    var volumeDial: PadDial? { deck.dials.first }

    var isLinked: Bool {
        if mode == .demo { return true }
        if case .connected = connection { return true }
        return false
    }

    var desktopName: String {
        if case .connected(let name) = connection { return name }
        return mode == .demo ? "DEMO" : ""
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

extension AppModel {
    /// One reading of everything the screens show, whatever the theme or
    /// screen mode. Values the Mac does not report stay nil.
    var state: ControllerState {
        var state = ControllerState()
        state.volume = volumeDial?.value ?? 0
        state.brightness = Double(UIScreen.main.brightness)
        state.playing = tiles.nowPlaying?.isPlaying == true
        state.currentApp = tiles.frontApp?.name
        state.trackTitle = tiles.nowPlaying?.title
        state.timerSeconds = timerSeconds(at: Date())
        state.timerRunning = tiles.timer.isRunning
        state.currentPageID = prefs.currentPageID
        state.connected = isLinked
        switch mode {
        case .unpaired: state.connectionMode = .unpaired
        case .demo: state.connectionMode = .demo
        case .paired: state.connectionMode = .paired
        }
        state.activeTheme = ThemeStore.shared.activeThemeID
        state.activeMode = activeMode
        state.isPro = plan.isPro
        state.preferences = prefs
        return state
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
