import SwiftUI
import UIKit
import DuoPadKit

/// Chooses the layout for the current posture and hosts the sheets.
struct PadView: View {
    @EnvironmentObject private var model: AppModel
    @State private var hinge: HingeStatus?
    @State private var pageID: String?
    @State private var screenIndex = 0
    @State private var showSettings = false
    @State private var showPro = false
    /// Debug aid for the simulator and for non-foldable devices.
    @AppStorage("postureOverride") private var postureOverride = ""

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let detected = PostureResolver.resolve(hinge: hinge, width: size.width, height: size.height)
            let posture = model.plan.effectivePosture(Posture(rawValue: postureOverride) ?? detected)
            let grid = PostureResolver.grid(for: posture, width: size.width, height: size.height)
            let deck = DeckContext(
                pages: pages, pageID: currentPage?.id, grid: grid,
                screens: Paginator.screens(of: currentPage?.keys ?? [], capacity: grid.capacity),
                screenIndex: $screenIndex,
                selectPage: { pageID = $0; screenIndex = 0 },
                openSettings: { showSettings = true },
                openPro: { showPro = true })

            ZStack {
                RetroPanel()
                switch posture {
                case .cover:
                    PocketLayout(deck: deck, landscape: size.width > size.height)
                case .tabletop:
                    TabletopSplit {
                        DeskUpper(deck: deck)
                    } lower: {
                        DeskLower(deck: deck)
                    }
                case .flat:
                    FullLayout(deck: deck, landscape: size.width > size.height)
                }
            }
            .animation(.snappy(duration: 0.25), value: posture)
        }
        .readHinge(into: $hinge)
        .sheet(isPresented: $showSettings) { SettingsView(postureOverride: $postureOverride) }
        .sheet(isPresented: $showPro) { ProSheet() }
    }

    private var pages: [PadPage] { model.plan.visiblePages(model.deck) }

    private var currentPage: PadPage? {
        pages.first { $0.id == pageID } ?? pages.first
    }
}

/// What every layout needs to draw keys and move between pages.
struct DeckContext {
    let pages: [PadPage]
    let pageID: String?
    let grid: GridSpec
    let screens: [[PadKey]]
    @Binding var screenIndex: Int
    let selectPage: (String) -> Void
    let openSettings: () -> Void
    let openPro: () -> Void

    var pageLabel: String {
        let total = max(1, screens.count)
        let current = min(screenIndex, total - 1) + 1
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        return total > 1 ? "PAGE \(two(current)) / \(two(total))" : "PAGE \(two(current))"
    }
}

// MARK: - Shared rows

/// The wordmark doubles as the way into settings.
struct BrandMark: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text("VU:DECK").font(.system(size: 17, weight: .black, design: .rounded))
                Image(systemName: "gearshape.fill").font(.system(size: 11)).opacity(0.45)
            }
            .foregroundStyle(Retro.legend)
            .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("설정")
    }
}

struct LinkLED: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        RetroLED(on: model.isLinked,
                 label: model.mode == .demo ? "DEMO" : (model.isLinked ? "MAC LINKED" : "NO LINK"))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.isLinked ? "Mac 연결됨" : "Mac 연결 안 됨")
    }
}

struct PageChips: View {
    let deck: DeckContext

    var body: some View {
        HStack(spacing: 8) {
            ForEach(deck.pages) { page in
                RetroChip(title: page.title, selected: page.id == (deck.pageID ?? deck.pages.first?.id)) {
                    deck.selectPage(page.id)
                }
            }
        }
    }
}

/// The key tray. Swiping moves between screens when a page has more keys
/// than fit. Free users see locked caps where Pro keys would be.
struct KeyTray: View {
    @EnvironmentObject private var model: AppModel
    let deck: DeckContext

    var body: some View {
        RetroWell {
            if deck.screens.isEmpty {
                Text("Mac의 키 편집에서 키를 추가해 주세요")
                    .font(Retro.legendFont(14))
                    .foregroundStyle(Retro.legend.opacity(0.6))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TabView(selection: deck.$screenIndex) {
                    ForEach(Array(deck.screens.enumerated()), id: \.offset) { index, keys in
                        KeyMatrix(keys: keys, grid: deck.grid,
                                  lockedFiller: !model.plan.isPro, openPro: deck.openPro)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .id(deck.pageID)
            }
        }
    }
}

struct KeyMatrix: View {
    @EnvironmentObject private var model: AppModel
    let keys: [PadKey]
    let grid: GridSpec
    var lockedFiller = false
    var openPro: () -> Void = {}

    var body: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 8
            let cellW = (geo.size.width - spacing * CGFloat(grid.columns - 1)) / CGFloat(grid.columns)
            let cellH = (geo.size.height - spacing * CGFloat(grid.rows - 1)) / CGFloat(grid.rows)
            VStack(spacing: spacing) {
                ForEach(0..<grid.rows, id: \.self) { row in
                    HStack(spacing: spacing) {
                        ForEach(0..<grid.columns, id: \.self) { column in
                            let index = row * grid.columns + column
                            Group {
                                if index < keys.count {
                                    let key = keys[index]
                                    RetroKeyCap(title: key.title, symbol: key.symbol, kind: RetroCapKind(key.emphasis)) {
                                        model.press(key)
                                    }
                                } else if lockedFiller {
                                    RetroKeyCap(title: "Pro", symbol: "lock.fill", kind: .locked, action: openPro)
                                } else {
                                    Color.clear
                                }
                            }
                            .frame(width: max(cellW, 0), height: max(cellH, 0))
                        }
                    }
                }
            }
        }
    }
}

struct ClockText: View {
    let size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(context.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                .font(Retro.lcdFont(size))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

struct TimerText: View {
    @EnvironmentObject private var model: AppModel
    let size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(ClockFormat.string(seconds: model.timerSeconds(at: context.date)))
                .font(Retro.lcdFont(size))
                .lineLimit(1)
        }
    }
}

extension AppModel {
    /// A binding for the volume dial that also tells the Mac.
    var volumeBinding: Binding<Double> {
        Binding(
            get: { self.volumeDial?.value ?? 0 },
            set: { value in
                if let dial = self.volumeDial { self.setDial(dial, to: value) }
            })
    }

    var volumeText: String { "VOL \(Int(((volumeDial?.value ?? 0) * 100).rounded()))%" }

    var songTitle: String { tiles.nowPlaying?.title ?? "—" }
    var songIsPlaying: Bool { tiles.nowPlaying?.isPlaying == true }
    var frontAppName: String { (tiles.frontApp?.name ?? "—").uppercased() }
}

/// This phone's own screen brightness, for a pad that stays on all day.
struct BrightnessFader: View {
    @State private var value = Double(UIScreen.main.brightness)

    var body: some View {
        RetroFader(title: "BRT", value: Binding(
            get: { value },
            set: { value = $0; UIScreen.main.brightness = CGFloat($0) }))
    }
}

// MARK: - Pocket: folded, cover screen

struct PocketLayout: View {
    @EnvironmentObject private var model: AppModel
    let deck: DeckContext
    let landscape: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                RetroLCD {
                    HStack(spacing: 12) {
                        ClockText(size: 44)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("NOW PLAYING").font(Retro.lcdFont(15))
                            Text(model.songTitle.uppercased()).font(Retro.lcdFont(22)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 64)
                VStack(alignment: .trailing, spacing: 6) {
                    BrandMark(action: deck.openSettings)
                    LinkLED()
                }
            }
            KeyTray(deck: deck)
            if deck.pages.count > 1 || deck.screens.count > 1 {
                HStack {
                    PageChips(deck: deck)
                    Spacer()
                    Text(deck.pageLabel).font(Retro.lcdFont(17)).foregroundStyle(Retro.legend)
                }
            }
        }
        .padding(12)
    }
}

// MARK: - Desk: half open, standing

struct DeskUpper: View {
    @EnvironmentObject private var model: AppModel
    let deck: DeckContext

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                BrandMark(action: deck.openSettings)
                Spacer()
                Text("DESK CONSOLE").font(Retro.lcdFont(18)).foregroundStyle(Retro.legend)
                Spacer()
                LinkLED()
            }
            HStack(spacing: 10) {
                RetroLCD {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("DESK CLOCK")
                            Spacer()
                            TimelineView(.periodic(from: .now, by: 60)) { context in
                                Text(context.date.formatted(.dateTime.weekday(.abbreviated).day(.twoDigits).month(.abbreviated)
                                    .locale(Locale(identifier: "en_US"))).uppercased())
                            }
                        }
                        .font(Retro.lcdFont(18))
                        Spacer(minLength: 0)
                        ClockText(size: 120)
                        Spacer(minLength: 0)
                        Rectangle().fill(Retro.ink).frame(height: 1).opacity(0.6)
                        HStack(alignment: .bottom) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("NOW PLAYING").font(Retro.lcdFont(16))
                                Text(model.songTitle.uppercased()).font(Retro.lcdFont(24)).lineLimit(1)
                                if let artist = model.tiles.nowPlaying?.artist, !artist.isEmpty {
                                    Text(artist.uppercased()).font(Retro.lcdFont(16)).lineLimit(1).opacity(0.7)
                                }
                            }
                            Spacer(minLength: 8)
                            RetroBars(active: model.songIsPlaying).frame(width: 96, height: 30)
                        }
                    }
                    .padding(12)
                }
                VStack(spacing: 10) {
                    RetroVUMeter(active: model.songIsPlaying)
                        .frame(maxHeight: .infinity)
                        .layoutPriority(1)
                    RetroLCD {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("FRONT APP").font(Retro.lcdFont(16))
                            Text(model.frontAppName).font(Retro.lcdFont(24)).lineLimit(1).minimumScaleFactor(0.5)
                            Spacer(minLength: 0)
                            Text("TIMER").font(Retro.lcdFont(16))
                            TimerText(size: 30)
                        }
                        .padding(10)
                    }
                    .frame(maxHeight: .infinity)
                    .layoutPriority(2)
                    .onTapGesture { model.timer(.toggle) }
                    .onLongPressGesture { model.timer(.reset) }
                    .accessibilityHint("탭하면 타이머 시작 또는 일시정지, 길게 누르면 초기화")
                }
                .frame(maxWidth: 190)
            }
        }
        .padding(12)
    }
}

struct DeskLower: View {
    @EnvironmentObject private var model: AppModel
    let deck: DeckContext

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                KeyTray(deck: deck)
                VStack(spacing: 8) {
                    Text("VOLUME").font(Retro.lcdFont(18)).foregroundStyle(Retro.legend)
                    RetroDial(value: model.volumeBinding)
                    RetroLCD(radius: 8) {
                        Text(model.volumeText).font(Retro.lcdFont(24))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(height: 44)
                }
                .frame(maxWidth: 170)
            }
            HStack(spacing: 12) {
                PageChips(deck: deck)
                RetroFader(title: "MASTER", value: model.volumeBinding)
                Text(deck.pageLabel).font(Retro.lcdFont(17)).foregroundStyle(Retro.legend).fixedSize()
            }
        }
        .padding(12)
    }
}

// MARK: - Full deck: fully open

struct FullLayout: View {
    @EnvironmentObject private var model: AppModel
    let deck: DeckContext
    let landscape: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                BrandMark(action: deck.openSettings)
                RetroLCD {
                    HStack(spacing: 14) {
                        ClockText(size: 40)
                        Spacer(minLength: 0)
                        Text("APP \(model.frontAppName)").lineLimit(1)
                        Spacer(minLength: 0)
                        HStack(spacing: 6) {
                            Text("TIMER")
                            TimerText(size: 22)
                        }
                        .onTapGesture { model.timer(.toggle) }
                        .onLongPressGesture { model.timer(.reset) }
                        Spacer(minLength: 0)
                        Text(model.volumeText)
                    }
                    .font(Retro.lcdFont(22))
                    .padding(.horizontal, 12)
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 56)
                LinkLED()
            }
            if landscape {
                HStack(spacing: 14) {
                    KeyTray(deck: deck)
                    controls.frame(maxWidth: 230)
                }
            } else {
                KeyTray(deck: deck)
                HStack(spacing: 14) {
                    VStack(spacing: 4) {
                        Text("JOG / VOLUME").font(Retro.lcdFont(17)).foregroundStyle(Retro.legend)
                        RetroDial(value: model.volumeBinding)
                    }
                    .frame(maxWidth: 170, maxHeight: 190)
                    VStack(spacing: 10) {
                        RetroFader(title: "VOL", value: model.volumeBinding)
                        BrightnessFader()
                        HStack {
                            PageChips(deck: deck)
                            Spacer()
                            Text(deck.pageLabel).font(Retro.lcdFont(17)).foregroundStyle(Retro.legend)
                        }
                    }
                }
            }
        }
        .padding(12)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Text("JOG / VOLUME").font(Retro.lcdFont(18)).foregroundStyle(Retro.legend)
            RetroDial(value: model.volumeBinding)
            RetroFader(title: "VOL", value: model.volumeBinding)
            BrightnessFader()
            Spacer(minLength: 0)
            PageChips(deck: deck)
            Text(deck.pageLabel).font(Retro.lcdFont(17)).foregroundStyle(Retro.legend)
        }
    }
}

extension Color {
    init(hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x3A3A3C
        self.init(red: Double((value >> 16) & 0xff) / 255,
                  green: Double((value >> 8) & 0xff) / 255,
                  blue: Double(value & 0xff) / 255)
    }
}
