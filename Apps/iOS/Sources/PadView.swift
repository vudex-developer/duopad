import SwiftUI
import DuoPadKit

struct PadView: View {
    @EnvironmentObject private var model: AppModel
    @State private var hinge: HingeStatus?
    @State private var pageID: String?
    @State private var showSettings = false
    @State private var showPro = false
    /// Debug aid for the simulator and for non-foldable devices.
    @AppStorage("postureOverride") private var postureOverride = ""

    var body: some View {
        GeometryReader { geo in
            let detected = PostureResolver.resolve(hinge: hinge, width: geo.size.width, height: geo.size.height)
            let posture = model.plan.effectivePosture(Posture(rawValue: postureOverride) ?? detected)
            let grid = PostureResolver.grid(for: posture, width: geo.size.width, height: geo.size.height)

            VStack(spacing: 0) {
                header
                switch posture {
                case .cover:
                    keyPager(grid: grid)
                case .tabletop:
                    TabletopSplit {
                        TileBoard().padding(12)
                    } lower: {
                        keyPager(grid: grid)
                    }
                case .flat:
                    VStack(spacing: 0) {
                        if model.plan.showsTiles {
                            TileBoard(compact: true).frame(height: 96).padding([.horizontal, .top], 12)
                        }
                        keyPager(grid: grid)
                        DialStrip().padding([.horizontal, .bottom], 12)
                    }
                }
            }
            .animation(.snappy(duration: 0.25), value: posture)
            .safeAreaInset(edge: .bottom) {
                if !model.plan.isPro {
                    Button { showPro = true } label: {
                        Label("Pro로 탁상·펼침 레이아웃과 상태 타일 열기", systemImage: "sparkles")
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.12), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
                }
            }
        }
        .readHinge(into: $hinge)
        .sheet(isPresented: $showSettings) { SettingsView(postureOverride: $postureOverride) }
        .sheet(isPresented: $showPro) { ProSheet() }
    }

    private var pages: [PadPage] { model.plan.visiblePages(model.deck) }

    private var currentPage: PadPage? {
        pages.first { $0.id == pageID } ?? pages.first
    }

    private var header: some View {
        HStack(spacing: 8) {
            ConnectionBadge()
            Spacer(minLength: 8)
            if pages.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(pages) { page in
                            Button(page.title) { pageID = page.id }
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(page.id == currentPage?.id ? Color.white.opacity(0.22) : Color.white.opacity(0.08),
                                            in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill").foregroundStyle(.white.opacity(0.6))
            }
            .accessibilityLabel("설정")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func keyPager(grid: GridSpec) -> some View {
        let screens = Paginator.screens(of: currentPage?.keys ?? [], capacity: grid.capacity)
        if screens.isEmpty {
            ContentUnavailableView("키가 없습니다", systemImage: "square.grid.2x2",
                                   description: Text("Mac의 DuoPad에서 키를 추가해 주세요."))
        } else {
            TabView {
                ForEach(Array(screens.enumerated()), id: \.offset) { _, keys in
                    KeyGrid(keys: keys, grid: grid)
                        .padding(12)
                        // Leave room for the page dots so they don't sit on the bottom row.
                        .padding(.bottom, screens.count > 1 ? 30 : 0)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: screens.count > 1 ? .automatic : .never))
            .id(currentPage?.id)
        }
    }
}

struct KeyGrid: View {
    @EnvironmentObject private var model: AppModel
    let keys: [PadKey]
    let grid: GridSpec

    var body: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 10
            let cellW = (geo.size.width - spacing * CGFloat(grid.columns - 1)) / CGFloat(grid.columns)
            let cellH = (geo.size.height - spacing * CGFloat(grid.rows - 1)) / CGFloat(grid.rows)
            VStack(spacing: spacing) {
                ForEach(0..<grid.rows, id: \.self) { row in
                    HStack(spacing: spacing) {
                        ForEach(0..<grid.columns, id: \.self) { column in
                            let index = row * grid.columns + column
                            Group {
                                if index < keys.count {
                                    KeyButton(key: keys[index]) { model.press(keys[index]) }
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

struct KeyButton: View {
    let key: PadKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: key.symbol)
                    .font(.system(size: 26, weight: .semibold))
                Text(key.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: key.tint), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressedKeyStyle())
        .accessibilityLabel(key.title)
    }
}

struct PressedKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .brightness(configuration.isPressed ? 0.15 : 0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

struct DialStrip: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            ForEach(model.deck.dials) { dial in
                HStack(spacing: 12) {
                    Image(systemName: dial.symbol).frame(width: 28)
                    Slider(value: Binding(
                        get: { dial.value },
                        set: { model.setDial(dial, to: $0) }
                    ))
                    .tint(.white)
                    .accessibilityLabel(dial.title)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }
}

struct ConnectionBadge: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.footnote).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
    }

    private var color: Color {
        if model.mode == .demo { return .yellow }
        switch model.connection {
        case .connected: return .green
        case .connecting: return .orange
        default: return .red
        }
    }

    private var text: String {
        if model.mode == .demo { return "데모 모드" }
        switch model.connection {
        case .connected(let name): return name
        case .connecting: return "연결 중"
        case .failed: return "Mac을 찾는 중"
        case .idle: return "연결 안 됨"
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
