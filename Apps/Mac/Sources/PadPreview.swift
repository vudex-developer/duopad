import SwiftUI
import DuoPadKit

/// The phone screen the key editor previews. Editor-only: never sent to the phone.
enum PreviewLayout: String, CaseIterable, Identifiable {
    case pocket, desk, full
    var id: String { rawValue }

    var title: String {
        switch self {
        case .pocket: return "Pocket"
        case .desk: return "Desk"
        case .full: return "Full Deck"
        }
    }

    var columns: Int { self == .full ? 5 : 4 }
    var rows: Int {
        switch self {
        case .pocket: return 2
        case .desk: return 3
        case .full: return 4
        }
    }
    var capacity: Int { columns * rows }

    /// "R1 C3", with the screen in front when the page needs more than one.
    func place(of index: Int, count: Int) -> String {
        let screen = index / capacity, slot = index % capacity
        let rc = "R\(slot / columns + 1) C\(slot % columns + 1)"
        return count > capacity ? "\(screen + 1)·\(rc)" : rc
    }
}

/// A neutral drawing of the pad: a cream plate with the keys in the order
/// the phone lays them out (Paginator), and placeholders for the LCD, gauge
/// and dial. Click a key to select it; drop a key on another to swap them.
struct PadPreview: View {
    let keys: [PadKey]
    let layout: PreviewLayout
    @Binding var selection: String?
    let swap: (String, String) -> Void
    @State private var screen = 0

    private var screens: [[PadKey]] { Paginator.screens(of: keys, capacity: layout.capacity) }

    private static let plate = Color(red: 0.91, green: 0.88, blue: 0.82)
    private static let plateEdge = Color(red: 0.78, green: 0.74, blue: 0.67)
    private static let glass = Color(red: 0.16, green: 0.20, blue: 0.14)
    private static let glassInk = Color(red: 0.62, green: 0.80, blue: 0.45)

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 10) {
                    displays
                    grid
                }
                if layout == .full { controls }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 18)
                    .fill(LinearGradient(colors: [Self.plate, Self.plate.opacity(0.92)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Self.plateEdge, lineWidth: 1))
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
            )
            pager
        }
        .frame(maxWidth: 640)
        .onChange(of: selection) { _, id in follow(id) }
        .onChange(of: layout) { _, _ in screen = 0; follow(selection) }
        .onChange(of: keys.count) { _, _ in screen = min(screen, max(0, screens.count - 1)) }
        .onAppear { follow(selection) }
    }

    /// Show the screen that holds the selected key.
    private func follow(_ id: String?) {
        guard let id, let index = keys.firstIndex(where: { $0.id == id }) else { return }
        screen = index / layout.capacity
    }

    // MARK: Parts

    @ViewBuilder
    private var displays: some View {
        HStack(spacing: 8) {
            lcd("MAIN LCD", flex: 3)
            if layout == .desk {
                gauge
                lcd("SUB LCD", flex: 2)
            }
        }
        .frame(height: layout == .pocket ? 34 : 44)
    }

    private func lcd(_ label: String, flex: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(Self.glass)
            .overlay(Text(label).font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(Self.glassInk.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.black.opacity(0.35), lineWidth: 1))
            .frame(maxWidth: .infinity)
            .layoutPriority(flex)
            .help("The LCDs are set on the iPhone: touch and hold one there.")
    }

    private var gauge: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(Color(red: 0.96, green: 0.92, blue: 0.80))
            .overlay(
                Text("VU").font(.system(size: 10, weight: .bold, design: .serif)).foregroundStyle(.black.opacity(0.55))
            )
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.black.opacity(0.3), lineWidth: 1))
            .frame(width: 70)
    }

    private var controls: some View {
        VStack(spacing: 14) {
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.35), Color(white: 0.15)], center: .topLeading, startRadius: 2, endRadius: 50))
                .overlay(Capsule().fill(.orange).frame(width: 3, height: 14).offset(y: -16))
                .frame(width: 64, height: 64)
            HStack(spacing: 14) {
                ForEach(0..<2, id: \.self) { _ in
                    Capsule().fill(.black.opacity(0.25)).frame(width: 6)
                        .overlay(RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.25)).frame(width: 18, height: 10))
                }
            }
            .frame(height: 110)
        }
        .frame(width: 80)
        .padding(.top, 4)
    }

    private var grid: some View {
        let page = screens.indices.contains(screen) ? screens[screen] : []
        return Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(0..<layout.rows, id: \.self) { row in
                GridRow {
                    ForEach(0..<layout.columns, id: \.self) { column in
                        let slot = row * layout.columns + column
                        if page.indices.contains(slot) {
                            cap(page[slot])
                        } else {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(.black.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                .frame(height: 58)
                        }
                    }
                }
            }
        }
    }

    private func cap(_ key: PadKey) -> some View {
        let selected = key.id == selection
        let fill: Color = {
            switch key.emphasis {
            case .accent: return Color(red: 0.93, green: 0.45, blue: 0.13)
            case .go: return Color(red: 0.45, green: 0.62, blue: 0.33)
            case nil: return Color(red: 0.96, green: 0.94, blue: 0.90)
            }
        }()
        let ink: Color = key.emphasis == nil ? Color(white: 0.12) : .white
        return VStack(spacing: 4) {
            Image(systemName: key.symbol).font(.system(size: 15))
            Text(key.title.uppercased())
                .font(.system(size: 9, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity)
        .frame(height: 58)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: [fill, fill.opacity(0.85)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.25), radius: 1.5, y: 2)
        )
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: selected ? 3 : 0))
        .opacity(key.locked == true ? 0.45 : 1)
        .contentShape(Rectangle())
        .onTapGesture { selection = key.id }
        .draggable(key.id)
        .dropDestination(for: String.self) { items, _ in
            guard let from = items.first, from != key.id else { return false }
            swap(from, key.id)
            return true
        }
        .help("\(key.title). Click to edit, drag onto another key to swap them.")
    }

    @ViewBuilder
    private var pager: some View {
        let count = max(1, screens.count)
        HStack(spacing: 10) {
            Button { screen -= 1 } label: { Image(systemName: "chevron.left") }
                .disabled(screen == 0)
            Text("Screen \(min(screen, count - 1) + 1) of \(count)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Button { screen += 1 } label: { Image(systemName: "chevron.right") }
                .disabled(screen >= count - 1)
            Spacer()
            Text("Drag a key onto another to swap them.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
    }
}
