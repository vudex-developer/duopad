import StoreKit
import SwiftUI
import DuoPadKit

/// The Design Store: shelves of themes, keycaps, displays, dials and sounds.
///
/// Prototype. In a development build a purchase is a simulation and every
/// control that starts one says so. In a build that ships, packs that are
/// not on sale yet read "Coming Soon" and cannot be bought.
///
/// Pushed inside a NavigationStack (Settings does this).
struct DesignStoreView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        DesignStoreContent(manager: model.entitlements)
    }
}

extension PackKind {
    var shelfTitle: String {
        switch self {
        case .theme: return String(localized: "Themes")
        case .keycap: return String(localized: "Keycaps")
        case .lcd: return String(localized: "Displays")
        case .dial: return String(localized: "Dials")
        case .sound: return String(localized: "Sounds")
        case .preset: return String(localized: "Creator Presets")
        }
    }

    var symbol: String {
        switch self {
        case .theme: return "square.grid.3x3.topleft.filled"
        case .keycap: return "keyboard"
        case .lcd: return "tv"
        case .dial: return "dial.medium"
        case .sound: return "speaker.wave.2"
        case .preset: return "square.stack.3d.up"
        }
    }
}

private enum StorePalette {
    static let page = Color(hex: "#F3EEE6")
    static let ink = Color(hex: "#1F1D1A")
    static let soft = Color(hex: "#1F1D1A").opacity(0.55)
    static let card = Color.white
}

private struct DesignStoreContent: View {
    @ObservedObject var manager: EntitlementManager
    @Environment(\.dismiss) private var dismiss
    @State private var selected: StoreItem?
    @State private var note: String?

    private let shelves: [PackKind] = [.theme, .keycap, .lcd, .dial, .sound, .preset]

    var body: some View {
        GeometryReader { geo in
            page(shelfEnd: Self.shelfEnd(size: geo.size, insets: geo.safeAreaInsets))
        }
    }

    /// Room left after the last card of a shelf. On the folded cover held on
    /// its side the camera sits over the far end of the row, and the system
    /// does not always report it as an inset on that side, so the row can
    /// be scrolled until its last card is clear of it.
    static func shelfEnd(size: CGSize, insets: EdgeInsets) -> CGFloat {
        guard size.width > size.height else { return 20 }
        let camera = max(insets.top, insets.leading, insets.trailing)
        return 20 + max(0, camera - insets.trailing)
    }

    private func page(shelfEnd: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                // The page draws its own way back and its own title. On the
                // folded cover the system navigation bar put the back button
                // beside the status area and the title in the wrong colour.
                VStack(alignment: .leading, spacing: 14) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Settings", systemImage: "chevron.left")
                            .font(.body.weight(.semibold))
                            .padding(.vertical, 8)
                            .padding(.trailing, 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Text("Design Store")
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(StorePalette.soft)
                }
                .padding(.horizontal, 20)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Collect your favorites.")
                        .font(.system(.title, design: .serif).weight(.semibold))
                    Text("A new look never changes your keys or your widgets.")
                        .font(.callout)
                        .foregroundStyle(StorePalette.soft)
                }
                .padding(.horizontal, 20)

                if EntitlementManager.simulationAvailable {
                    PrototypeBanner().padding(.horizontal, 20)
                }

                ForEach(shelves, id: \.self) { kind in
                    // A build that ships shows only what can be had: an item
                    // sold on its own appears once its App Store product exists.
                    let items = manager.catalog.items(of: kind).filter {
                        EntitlementManager.simulationAvailable || $0.availability != .purchase
                            || manager.product(for: $0) != nil
                            || manager.entitlements.ownedPacks.contains($0.id)
                    }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Label(kind.shelfTitle, systemImage: kind.symbol)
                                .font(.headline)
                                .padding(.horizontal, 20)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(items) { item in
                                        Button { selected = item } label: {
                                            StoreCard(item: item, manager: manager)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.leading, 20)
                                .padding(.trailing, shelfEnd)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Button("Restore Purchases") {
                        Task { note = await manager.restore() }
                    }
                    if let note {
                        Text(note).font(.footnote).foregroundStyle(StorePalette.soft)
                    }
                    Text("Designs with a price are sold one by one and are yours to keep. Pro is a separate licence: buying a design does not unlock Pro features, and Pro covers only the designs marked as coming with Pro.")
                        .font(.footnote)
                        .foregroundStyle(StorePalette.soft)
                }
                .padding(.horizontal, 20)
            }
            .padding(.vertical, 20)
        }
        .foregroundStyle(StorePalette.ink)
        .background(StorePalette.page.ignoresSafeArea())
        .navigationTitle("Design Store")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        // The system clock is white in this dark app and would be lost on
        // the light page, so the page hides it, as the deck does.
        .statusBarHidden()
        // The store is a light page inside a dark app. Only this page is
        // told so: a preferred colour scheme would turn Settings light too.
        .environment(\.colorScheme, .light)
        .sheet(item: $selected) { item in
            StoreItemSheet(item: item, manager: manager)
        }
    }
}

private struct PrototypeBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "testtube.2")
            VStack(alignment: .leading, spacing: 2) {
                Text("Prototype store").font(.subheadline.weight(.semibold))
                Text("Purchases here are simulated. No payment is taken and nothing is charged.")
                    .font(.footnote)
            }
        }
        .foregroundStyle(Color(hex: "#7A3E00"))
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "#FFE2B8"), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Stands in for a product photograph until the artwork ships: the
/// item's own materials as blocks of colour.
private struct SwatchArt: View {
    let item: StoreItem

    var body: some View {
        let colours = item.swatch.isEmpty ? ["#CCCCCC"] : item.swatch
        ZStack {
            Color(hex: colours[0])
            switch item.kind {
            case .dial:
                Circle()
                    .fill(Color(hex: colours.last ?? colours[0]))
                    .overlay(Circle().stroke(.black.opacity(0.15), lineWidth: 1))
                    .overlay(alignment: .top) {
                        Capsule().fill(.white.opacity(0.8)).frame(width: 3, height: 12).padding(.top, 6)
                    }
                    .padding(18)
                    .shadow(color: .black.opacity(0.25), radius: 5, y: 3)
            case .lcd:
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(hex: colours[0]))
                    .overlay(
                        Text("12:08")
                            .font(.system(size: 26, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color(hex: colours.last ?? "#FFFFFF")))
                    .padding(10)
            case .sound:
                let bars: [CGFloat] = [14, 30, 46, 24, 38, 18, 10]
                HStack(alignment: .center, spacing: 5) {
                    ForEach(bars.indices, id: \.self) { index in
                        Capsule()
                            .fill(Color(hex: colours.last ?? colours[0]))
                            .frame(width: 5, height: bars[index])
                    }
                }
            default:
                HStack(spacing: 6) {
                    ForEach(Array(colours.dropFirst().enumerated()), id: \.offset) { _, hex in
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color(hex: hex))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(.black.opacity(0.08), lineWidth: 1))
                            .shadow(color: .black.opacity(0.18), radius: 2, y: 2)
                            .frame(width: 30, height: 34)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

extension EntitlementManager {
    /// The one line under an item's name.
    func status(of item: StoreItem) -> String {
        if isInUse(item) { return String(localized: "In use") }
        switch item.availability {
        case .included:
            return String(localized: "Included")
        case .pro:
            return isPro ? String(localized: "Included with Pro") : String(localized: "Comes with Pro")
        case .purchase:
            if entitlements.ownedPacks.contains(item.id) { return String(localized: "Owned") }
            // The App Store's own price, in the buyer's currency.
            if let product = product(for: item) { return product.displayPrice }
            return Self.simulationAvailable ? String(localized: "Prototype") : String(localized: "Coming Soon")
        }
    }
}

private struct StoreCard: View {
    let item: StoreItem
    @ObservedObject var manager: EntitlementManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SwatchArt(item: item)
                .frame(width: 168, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(manager.status(of: item)).font(.footnote).foregroundStyle(StorePalette.soft)
            }
            .padding(.horizontal, 4)
        }
        .padding(8)
        .frame(width: 184, alignment: .leading)
        .background(StorePalette.card, in: RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
    }
}

private struct StoreItemSheet: View {
    let item: StoreItem
    @ObservedObject var manager: EntitlementManager
    @Environment(\.dismiss) private var dismiss
    @State private var confirmTest = false
    @State private var showPro = false

    private var installed: Bool { EntitlementManager.installedItems.contains(item.id) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SwatchArt(item: item)
                        .frame(maxWidth: .infinity)
                        .frame(height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 18))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.kind.shelfTitle.uppercased())
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(StorePalette.soft)
                        Text(item.name).font(.system(.title2, design: .serif).weight(.semibold))
                        Text(item.tagline).font(.callout).foregroundStyle(StorePalette.soft)
                    }

                    if !installed {
                        Label("The artwork for this design is not in this build yet. The colours above stand in for it. If you choose it, your choice is saved and takes effect when the design arrives.",
                              systemImage: "shippingbox")
                            .font(.footnote)
                            .foregroundStyle(StorePalette.soft)
                    }

                    actions

                    Text("Your keys, pages and widgets stay exactly as they are. A design does not unlock Pro features.")
                        .font(.footnote)
                        .foregroundStyle(StorePalette.soft)
                }
                .padding(20)
            }
            .foregroundStyle(StorePalette.ink)
            .background(StorePalette.page.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(StorePalette.page, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .confirmationDialog("Test purchase", isPresented: $confirmTest, titleVisibility: .visible) {
                Button("Complete Test Purchase") { manager.simulateBuy(item) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This is a simulation in a development build. No payment is taken and nothing is bought.")
            }
            .sheet(isPresented: $showPro) {
                // The Pro sheet keeps the app's own dark look.
                UpgradeSheet(trigger: item.kind == .lcd ? .lcdStyle : .premiumTheme)
                    .environment(\.colorScheme, .dark)
            }
        }
        .environment(\.colorScheme, .light)
    }

    @ViewBuilder private var actions: some View {
        if manager.isInUse(item) {
            Label("In use", systemImage: "checkmark.circle.fill").font(.headline)
        } else if manager.mayApply(item) {
            Button {
                manager.apply(item)
            } label: {
                Text("Use This Design").font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(StorePalette.ink)
        } else {
            switch item.availability {
            case .pro:
                Button {
                    showPro = true
                } label: {
                    Text("Comes with Pro").font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(StorePalette.ink)
            case .purchase:
                if let product = manager.product(for: item) {
                    Button {
                        Task { await manager.buy(item) }
                    } label: {
                        Text("Buy \(product.displayPrice)")
                            .font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(StorePalette.ink)
                    .disabled(manager.store.isBusy)
                } else if !EntitlementManager.simulationAvailable {
                    Text("Coming Soon").font(.headline).foregroundStyle(StorePalette.soft)
                }
                if EntitlementManager.simulationAvailable {
                    Button {
                        confirmTest = true
                    } label: {
                        Text("Test Purchase")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)
                    .tint(StorePalette.ink)
                    TestPurchaseNote()
                    if let cents = item.priceUSDCents {
                        Text("Planned price \(Pricing.usd(cents: cents)). Not an App Store price.")
                            .font(.footnote)
                            .foregroundStyle(StorePalette.soft)
                    }
                }
                if let message = manager.store.message {
                    Text(message).font(.footnote).foregroundStyle(StorePalette.soft)
                }
            case .included:
                EmptyView()
            }
        }
    }
}
