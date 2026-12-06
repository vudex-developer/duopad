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

/// A plain drawing of the pad, not a theme: a dark panel with rounded grey
/// tiles, keys in the order the phone lays them out (Paginator), and tiles
/// of the same kind where the LCD, gauge and dial go. Click a key to select it; drop a key on another to swap them.
struct PadPreview: View {
    let keys: [PadKey]
    let layout: PreviewLayout
    @Binding var selection: String?
    let swap: (String, String) -> Void
    @State private var screen = 0

    private var screens: [[PadKey]] { Paginator.screens(of: keys, capacity: layout.capacity) }

    private static let panel = Color(white: 0.09)
    private static let tile = Color(white: 0.19)
    private static let dim = Color(white: 0.55)
    private static let radius: CGFloat = 16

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
            .background(RoundedRectangle(cornerRadius: 24).fill(Self.panel))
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
        RoundedRectangle(cornerRadius: Self.radius * 0.75)
            .fill(Self.tile)
            .overlay(Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(Self.dim))
            .frame(maxWidth: .infinity)
            .layoutPriority(flex)
            .help("The LCDs are set on the iPhone: touch and hold one there.")
    }

    private var gauge: some View {
        RoundedRectangle(cornerRadius: Self.radius * 0.75)
            .fill(Self.tile)
            .overlay(Image(systemName: "gauge.with.needle").foregroundStyle(Self.dim))
            .frame(width: 70)
    }

    private var controls: some View {
        VStack(spacing: 14) {
            Circle()
                .fill(Self.tile)
                .overlay(Capsule().fill(Self.dim).frame(width: 3, height: 12).offset(y: -18))
                .frame(width: 64, height: 64)
            HStack(spacing: 14) {
                ForEach(0..<2, id: \.self) { _ in
                    Capsule().fill(Self.tile).frame(width: 18)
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
                            RoundedRectangle(cornerRadius: Self.radius)
                                .fill(Self.tile.opacity(0.35))
                                .frame(height: 64)
                        }
                    }
                }
            }
        }
    }

    private func cap(_ key: PadKey) -> some View {
        let selected = key.id == selection
        return VStack(spacing: 5) {
            Image(systemName: key.symbol).font(.system(size: 17))
            Text(key.title)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(Color(white: 0.75))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .frame(height: 64)
        .background(RoundedRectangle(cornerRadius: Self.radius).fill(selected ? Color(white: 0.27) : Self.tile))
        .overlay(RoundedRectangle(cornerRadius: Self.radius).strokeBorder(Color.accentColor, lineWidth: selected ? 2 : 0))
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
