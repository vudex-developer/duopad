import Combine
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

    let store: ProStore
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

    /// Licence and design ownership. Everything that needs to know whether
    /// something may be used asks this.
    let entitlements: EntitlementManager

    /// Every screen and every built-in key is free. Pro lifts the limit on
    /// user-defined keys and adds personalisation.
    var plan: PlanLimits { PlanLimits(entitlements.entitlements) }

    private var bag = Set<AnyCancellable>()

    /// Pending, Success and Error by key id, while they are on show.
    @Published private(set) var keyResults: [String: KeyFunctionState] = [:]
    private var resultTimers: [String: Task<Void, Never>] = [:]
    /// Whether this desktop reports the outcome of each key. An older
    /// companion does not, and its keys must not wait for an answer.
    private var desktopSendsResults = false
    @Published private var demoMuted = false

    private var client: PadClient?
    private var pendingDial: (String, Double)?
    private var dialFlush: Task<Void, Never>?
    private var demoWatch = Stopwatch()

    init() {
        let proStore = ProStore()
        store = proStore
        entitlements = EntitlementManager(store: proStore)
        if let info = PairingStore.load() {
            mode = .paired(info)
            // Until the Mac answers (or while it cannot), the keys keep
            // their names: the last deck it sent, else the built-in one.
            deck = Self.savedDeck() ?? DefaultDeck.mac.face
            connect(info)
        } else {
            mode = .unpaired
        }
        store.$isPro.assign(to: &$ownsPro)
        // Views that watch this model also follow the entitlements.
        entitlements.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &bag)
        // The Mac applies the free plan's key limit, so it is told the plan.
        entitlements.$entitlements
            .map(\.isPro)
            .removeDuplicates()
            .sink { [weak self] isPro in self?.client?.send(.plan(.init(isPro: isPro))) }
            .store(in: &bag)
        // Sounds and haptics follow the user's settings and the theme.
        FeedbackEngine.shared.settings = { [weak self] in
            let prefs = self?.prefs ?? Preferences()
            return FeedbackSettings(soundEnabled: prefs.soundEnabled, soundVolume: prefs.soundVolume,
                                    hapticEnabled: prefs.hapticEnabled)
        }
        // The entitlements say which theme to draw; the theme engine draws it.
        ThemeStore.shared.select(entitlements.activeThemeID)
        FeedbackEngine.shared.use(soundPack: ThemeStore.shared.active.soundPack)
        entitlements.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                ThemeStore.shared.select(self.entitlements.activeThemeID)
            }
            .store(in: &bag)
        #if DEBUG
        // Pairs a simulator without the system "open in DuoPad?" prompt:
        // SIMCTL_CHILD_DUOPAD_PAIRING_URL=<url> xcrun simctl launch booted app.duopad.ios
        if let string = ProcessInfo.processInfo.environment["DUOPAD_PAIRING_URL"],
           let info = PairingInfo(string: string) {
            pair(with: info)
        }
        // Store screenshots need no taps: -StoreScreenshots opens demo mode,
        // and -StoreScreenshotsPro also opens the Pro sheet.
        if Self.storeScreenshots {
            startDemo()
            if ProcessInfo.processInfo.arguments.contains("-StoreScreenshotsPro") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    self?.entitlements.requestUpgrade(.browse)
                }
            }
        }
        #endif
    }

    // MARK: Pairing

    func pair(with info: PairingInfo) {
        levelFeed.stopDemo()
        PairingStore.save(info)
        mode = .paired(info)
        deck = Self.savedDeck() ?? DefaultDeck.mac.face
        connect(info)
    }

    func unpair() {
        client?.stop()
        client = nil
        PairingStore.clear()
        UserDefaults.standard.removeObject(forKey: Self.savedDeckKey)
        deck = .empty
        tiles = TileState()
        connection = .idle
        mode = .unpaired
    }

    /// DEBUG only: launched with `-StoreScreenshots`, demo mode looks like
    /// a linked Mac (no DEMO labels, no tip, a neutral track name) so that
    /// App Store screenshots can be taken from it. Release builds never
    /// do this.
    static let storeScreenshots: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-StoreScreenshots")
        #else
        return false
        #endif
    }()

    /// Demo mode that should say so on screen.
    var showsDemoLabels: Bool { mode == .demo && !Self.storeScreenshots }

    func startDemo() {
        client?.stop()
        client = nil
        demoWatch = Stopwatch()
        deck = DefaultDeck.mac.face
        tiles = DefaultDeck.demoTiles
        if Self.storeScreenshots {
            tiles.nowPlaying = NowPlayingTile(title: "Night Drive", artist: "Studio Session", isPlaying: true)
        }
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
        desktopSendsResults = false
        let client = PadClient(info: info, deviceID: DeviceIdentity.id, deviceName: UIDevice.current.name)
        client.onState = { [weak self] state in
            #if DEBUG
            NSLog("[DuoPad] connection state: %@", String(describing: state))
            #endif
            self?.connection = state
            if case .connected = state, let self {
                self.client?.send(.plan(.init(isPro: self.entitlements.isPro)))
            }
        }
        client.onMessage = { [weak self] message in self?.handle(message) }
        self.client = client
        client.start()
    }

    private static let savedDeckKey = "lastDeck.v1"

    /// The deck the Mac sent last time, kept so that the keys have names
    /// before the link is up, or when the Mac cannot be reached.
    private static func savedDeck() -> PadDeck? {
        guard let data = UserDefaults.standard.data(forKey: savedDeckKey) else { return nil }
        return try? JSONDecoder().decode(PadDeck.self, from: data)
    }

    private func handle(_ message: PadMessage) {
        switch message {
        case .deck(let deck):
            #if DEBUG
            NSLog("[DuoPad] deck received: %d pages, %d dials", deck.pages.count, deck.dials.count)
            #endif
            self.deck = deck
            if let data = try? JSONEncoder().encode(deck) {
                UserDefaults.standard.set(data, forKey: Self.savedDeckKey)
            }
        case .levels(let levels):
            levelFeed.push(levels)
        case .icons(let icons):
            KeyImageStore.shared.store(icons.icons)
        case .keyResult(let result):
            noteKeyResult(keyID: result.keyID, ok: result.ok)
        case .tiles(let tiles):
            self.tiles = tiles
            // The dial follows a volume change made on the desktop, unless
            // the user is turning it right now.
            if let volume = tiles.volume, pendingDial == nil, dialFlush == nil,
               let index = deck.dials.firstIndex(where: { $0.id == DefaultDeck.volumeDialID }),
               abs(deck.dials[index].value - volume) > 0.005 {
                deck.dials[index].value = volume
            }
            self.tilesReceivedAt = Date()
        default:
            break
        }
    }

    // MARK: Input

    /// A key was released on the pad. Sound and touch feedback are the
    /// keycap's own business (`KeycapButton`); this only runs the command.
    func press(_ key: PadKey) {
        if key.locked == true {
            // A user-defined key past the free limit. The offer shows once
            // per launch; after that the key only clicks.
            entitlements.requestUpgrade(.keyLimit, intent: .passive)
            return
        }
        lastPressedKeyID = key.id
        log(key)
        if mode == .demo {
            switch DefaultDeck.mac.action(forKey: key.id) {
            case .timer(let command): demoTimer(command)
            case .media(.mute): demoMuted.toggle()
            case .media(.playPause): tiles.nowPlaying?.isPlaying.toggle()
            default: break
            }
            return
        }
        guard isLinked, let client else {
            // Nothing to send it to. Say so on the key instead of doing nothing.
            showResult(.error, on: key.id)
            return
        }
        client.send(.keyPress(.init(keyID: key.id)))
        if desktopSendsResults { awaitResult(on: key.id) }
    }

    private func log(_ key: PadKey) {
        let outcome: ActionEvent.Outcome = mode == .demo ? .demo : (isLinked ? .sent : .offline)
        actionLog.record(keyID: key.id, actionID: deck.actionIDs?[key.id], outcome: outcome)
    }

    /// A key held down. Timer keys reset on a hold; the Mac decides, as
    /// with every key. Other keys act as if tapped.
    func hold(_ key: PadKey) {
        guard key.locked != true else { return }
        lastPressedKeyID = key.id
        log(key)
        if mode == .demo {
            if let action = DefaultDeck.mac.action(forKey: key.id), case .timer = action {
                demoTimer(.reset)
            }
            return
        }
        guard isLinked, let client else {
            showResult(.error, on: key.id)
            return
        }
        client.send(.keyPress(.init(keyID: key.id, held: true)))
        if desktopSendsResults { awaitResult(on: key.id) }
    }

    // MARK: Key state

    /// What a key's cap should show: a running command or its outcome if
    /// there is one, otherwise whether the key's function is on.
    func keyState(for key: PadKey) -> KeyFunctionState {
        if let result = keyResults[key.id] { return result }
        // The deck names each key's action. Values the Mac does not report
        // (recording, camera, focus) stay unknown,
        // and an unknown value never shows a key as on.
        return KeyFunctionState.derive(actionID: deck.actionIDs?[key.id],
                                       playing: tiles.nowPlaying?.isPlaying,
                                       muted: mode == .demo ? demoMuted : tiles.muted,
                                       timerRunning: tiles.timer.isRunning)
    }

    /// The desktop ran a key's command, or could not.
    func noteKeyResult(keyID: String, ok: Bool) {
        desktopSendsResults = true
        actionLog.resolve(keyID: keyID, ok: ok)
        showResult(ok ? .success : .error, on: keyID)
    }

    /// Pending until the desktop answers. No answer in time is a failure.
    private func awaitResult(on keyID: String) {
        keyResults[keyID] = .pending
        resultTimers[keyID]?.cancel()
        resultTimers[keyID] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(InteractionTiming.pendingTimeout * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.showResult(.error, on: keyID)
        }
    }

    private func showResult(_ state: KeyFunctionState, on keyID: String) {
        if state == .error { FeedbackEngine.shared.play(.error) }
        keyResults[keyID] = state
        resultTimers[keyID]?.cancel()
        resultTimers[keyID] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(InteractionTiming.resultFlash * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.keyResults[keyID] = nil
            self?.resultTimers[keyID] = nil
        }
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
        if mode == .demo { return Self.storeScreenshots ? "MY MAC" : "DEMO" }
        return ""
    }

    func timer(_ command: TimerCommand) {
        FeedbackEngine.shared.play(.keyUp)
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
        state.muted = mode == .demo ? demoMuted : tiles.muted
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
