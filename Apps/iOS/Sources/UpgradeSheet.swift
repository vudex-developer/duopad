import StoreKit
import SwiftUI
import DuoPadKit

/// The Pro offer. It opens only from the moments in `UpgradeTrigger`, says
/// why it opened, and closes without changing any setting.
struct UpgradeSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var trigger: UpgradeTrigger = .browse

    var body: some View {
        UpgradeSheetContent(manager: model.entitlements, store: model.store,
                            pricing: model.entitlements.pricing, trigger: trigger) { dismiss() }
    }
}

extension UpgradeTrigger {
    /// Why the offer is on screen, in the user's terms.
    var headline: String {
        switch self {
        case .proWidget: return String(localized: "This widget is part of Pro")
        case .lcdStyle: return String(localized: "More display styles come with Pro")
        case .keyLimit: return String(localized: "The free plan includes \(FreeLimits.customKeys) keys of your own")
        case .extraProfile: return String(localized: "More profiles come with Pro")
        case .extraPage: return String(localized: "More pages come with Pro")
        case .macro: return String(localized: "Macros are part of Pro")
        case .premiumTheme: return String(localized: "This theme comes with Pro")
        case .autoSwitch: return String(localized: "Automatic switching is part of Pro")
        case .browse: return String(localized: "Make it yours")
        }
    }

    var detail: String {
        switch self {
        case .keyLimit:
            return String(localized: "The built-in keys always work. Pro removes the limit on keys you set up yourself.")
        case .browse:
            return String(localized: "Free gives you the whole deck. Pro is for making it your own.")
        default:
            return String(localized: "You can keep looking around. Nothing you have set up changes.")
        }
    }
}

private struct UpgradeSheetContent: View {
    @ObservedObject var manager: EntitlementManager
    @ObservedObject var store: ProStore
    @ObservedObject var pricing: PricingPolicyStore
    let trigger: UpgradeTrigger
    let close: () -> Void
    @State private var confirmTest = false
    @State private var note: String?

    /// What Pro adds in 1.0. Only what works in this build is listed: the
    /// store listing and this sheet must not offer a feature that is not
    /// there (Global Release Plan v1.0, section 6). Profiles and pages and
    /// macros stay off this list until they are
    /// verified against a real Mac; flip a row to true when that happens.
    private static let planned: [(String, LocalizedStringKey, LocalizedStringKey, Bool)] = [
        ("paintpalette", "Premium themes", "Every premium theme in the app comes with Pro", true),
        ("rectangle.3.group", "LCD widgets and display styles", "Focus timer, world clock, and volume and battery gauges, in the display style you choose", true),
        ("keyboard", "Unlimited keys of your own", "No limit on the shortcuts you set up", true),
        ("arrow.triangle.2.circlepath", "Switching with your Mac app", "The LCD changes widget with the app in front on your Mac", true),
        ("square.stack.3d.up", "Profiles and pages", "Separate sets for each kind of work", false),
        ("bolt", "Macros", "Several steps on one key", false),
    ]

    private var features: [(String, LocalizedStringKey, LocalizedStringKey)] {
        Self.planned.filter(\.3).map { ($0.0, $0.1, $0.2) }
    }

    /// What the launch period means for this buyer, in their own currency
    /// and date format. It names the price that applies afterwards. It is
    /// not worded as a reduction, because nobody has paid that price yet.
    private var launchLine: String? {
        guard let product = store.product,
              let offer = pricing.policy.launchOffer(storefront: store.storefront, price: product.price,
                                                     currency: product.priceFormatStyle.currencyCode) else { return nil }
        let after = offer.priceAfter.formatted(product.priceFormatStyle)
        if let until = offer.endsAt?.formatted(date: .long, time: .omitted) {
            return String(localized: "Launch price until \(until). From then on the price is \(after).")
        }
        return String(localized: "Launch price. After the launch period the price is \(after).")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(trigger.headline).font(.title3.bold())
                        Text(trigger.detail).font(.callout).foregroundStyle(.secondary)
                    }

                    ForEach(features, id: \.0) { symbol, title, detail in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: symbol).font(.title3).frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title).font(.headline)
                                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }

                    if manager.isPro {
                        Label("Pro is unlocked", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(.green)
                    } else {
                        purchaseButtons
                    }

                    if !manager.isPro, let launchLine {
                        Label(launchLine, systemImage: "calendar")
                            .font(.subheadline.weight(.semibold))
                    }

                    Text(EntitlementManager.designStoreAvailable
                         ? "Buy once and keep it. This is not a subscription. Design packs in the Design Store are sold separately."
                         : "Buy once and keep it. This is not a subscription.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if let line = note ?? store.message {
                        Text(line).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(24)
            }
            .navigationTitle("Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Not Now", action: close) }
            }
            .task {
                await store.load()
                await pricing.refresh()
            }
            .onChange(of: manager.isPro) { _, owned in
                // Back to exactly where the user was, now unlocked.
                if owned { close() }
            }
            .confirmationDialog("Test purchase", isPresented: $confirmTest, titleVisibility: .visible) {
                Button("Complete Test Purchase") { manager.simulateBuyPro() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This is a simulation in a development build. No payment is taken and nothing is bought.")
            }
        }
    }

    @ViewBuilder private var purchaseButtons: some View {
        // The price is the App Store's, in the buyer's currency. Until it
        // has loaded there is nothing to buy and no figure is shown.
        if let product = store.product {
            Button {
                Task { await store.buy() }
            } label: {
                Text("Buy Pro \(product.displayPrice)")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.isBusy)
        } else {
            VStack(spacing: 6) {
                Button {
                    Task { await store.load() }
                } label: {
                    Text("Buy Pro")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled(true)
                Text("The price is loading from the App Store.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        if EntitlementManager.simulationAvailable {
            VStack(spacing: 6) {
                Button {
                    confirmTest = true
                } label: {
                    Text("Test Purchase")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                TestPurchaseNote()
            }
        }
        Button("Restore Purchases") {
            Task { note = await manager.restore() }
        }
        .frame(maxWidth: .infinity)
        .disabled(store.isBusy)
    }
}

/// Shown next to every simulated purchase control.
struct TestPurchaseNote: View {
    var body: some View {
        Label("Simulation. No payment is taken.", systemImage: "testtube.2")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.orange)
    }
}
