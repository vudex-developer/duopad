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

/// A plain drawing of the keypad, not a theme: a dark panel with rounded
/// grey tiles, keys in the order the phone lays them out (Paginator). Click a key to select it; drop a key on another to swap them.
struct PadPreview: View {
    let keys: [PadKey]
    let layout: PreviewLayout
    @Binding var selection: String?
    let swap: (String, String) -> Void
    let moveTo: (String, Int) -> Void
    /// Adds a key of this kind after the last one. nil when the plan's key
    /// limit is reached.
    var add: ((NewKeyKind) -> Void)? = nil
    @State private var screen = 0

    private var screens: [[PadKey]] { Paginator.screens(of: keys, capacity: layout.capacity) }

    private static let panel = Color(white: 0.09)
    private static let tile = Color(white: 0.19)
    private static let radius: CGFloat = 16

    var body: some View {
        VStack(spacing: 8) {
            Label("Click a key to edit  ·  Click + to add one  ·  Drag a key onto another to swap", systemImage: "hand.draw")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            grid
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
                            emptySlot
                                .dropDestination(for: String.self) { items, _ in
                                    guard let id = items.first else { return false }
                                    moveTo(id, screen * layout.capacity + slot)
                                    return true
                                }
                        }
                    }
                }
            }
        }
    }

    /// An empty place: click it to add a key there (keys fill from the
    /// front, so a new key goes after the last one).
    private var emptySlot: some View {
        Menu {
            ForEach(NewKeyKind.allCases) { kind in
                Button { add?(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
            }
        } label: {
            RoundedRectangle(cornerRadius: Self.radius)
                .fill(Self.tile.opacity(0.35))
                .overlay(Image(systemName: "plus").font(.system(size: 15)).foregroundStyle(.white.opacity(add == nil ? 0.15 : 0.45)))
                .frame(height: 64)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .disabled(add == nil)
        .help(add == nil ? "The free plan's key limit is reached" : "Add a key here")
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
            Spacer()
            Button { screen -= 1 } label: { Image(systemName: "chevron.left") }
                .disabled(screen == 0)
            Text("Screen \(min(screen, count - 1) + 1) of \(count)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Button { screen += 1 } label: { Image(systemName: "chevron.right") }
                .disabled(screen >= count - 1)
            Spacer()
        }
        .buttonStyle(.borderless)
    }
}

/// What a key added from an empty place in the preview starts as.
enum NewKeyKind: String, CaseIterable, Identifiable {
    case app, website, shortcut
    var id: String { rawValue }
    var title: String {
        switch self {
        case .app: return "Open an App…"
        case .website: return "Open a Website"
        case .shortcut: return "Keyboard Shortcut"
        }
    }
    var symbol: String {
        switch self {
        case .app: return "app"
        case .website: return "globe"
        case .shortcut: return "command"
        }
    }
}
