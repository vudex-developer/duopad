import SwiftUI
import DuoPadKit

/// The Pro offer. It opens only from the moments in `UpgradeTrigger`, says
/// why it opened, and closes without changing any setting.
struct UpgradeSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var trigger: UpgradeTrigger = .browse

    var body: some View {
        UpgradeSheetContent(manager: model.entitlements, store: model.store, trigger: trigger) { dismiss() }
    }
}

extension UpgradeTrigger {
    /// Why the offer is on screen, in the user's terms.
    var headline: String {
        switch self {
        case .proWidget: return "This widget is part of Pro"
        case .lcdStyle: return "More display styles come with Pro"
        case .keyLimit: return "The free plan includes \(FreeLimits.customKeys) keys of your own"
        case .extraProfile: return "More profiles come with Pro"
        case .extraPage: return "More pages come with Pro"
        case .macro: return "Macros are part of Pro"
        case .premiumTheme: return "This theme comes with Pro"
        case .autoSwitch: return "Automatic switching is part of Pro"
        case .browse: return "Make it yours"
        }
    }

    var detail: String {
        switch self {
        case .keyLimit:
            return "The built-in keys always work. Pro removes the limit on keys you set up yourself."
        case .browse:
            return "Free gives you the whole deck. Pro is for making it your own."
        default:
            return "You can keep looking around. Nothing you have set up changes."
        }
    }
}

private struct UpgradeSheetContent: View {
    @ObservedObject var manager: EntitlementManager
    @ObservedObject var store: ProStore
    let trigger: UpgradeTrigger
    let close: () -> Void
    @State private var confirmTest = false
    @State private var note: String?

    private let features: [(String, String, String)] = [
        ("rectangle.3.group", "LCD widgets", "Calendar, system monitor, focus timer, render monitor and more"),
        ("keyboard", "Unlimited keys of your own", "No limit on the shortcuts you set up"),
        ("square.stack.3d.up", "Profiles and pages", "Separate sets for each kind of work"),
        ("bolt", "Macros", "Several steps on one key"),
        ("arrow.triangle.2.circlepath", "Automatic switching", "Follows the app in front on your Mac"),
        ("paintpalette", "Premium designs", "The themes and display styles that come with Pro"),
    ]

    private var price: String { store.product?.displayPrice ?? Pricing.proDisplay }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(trigger.headline).font(.title3.bold())
                        Text(trigger.detail).font(.callout).foregroundStyle(.secondary)
                    }

                    ForEach(features, id: \.1) { symbol, title, detail in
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

                    if !manager.isPro,
                       let launch = Pricing.launchNote(price: store.product?.price,
                                                       currencyCode: store.product?.priceFormatStyle.currencyCode) {
                        Label(launch, systemImage: "tag")
                            .font(.subheadline.weight(.semibold))
                    }

                    Text("Buy once and keep it. This is not a subscription. Design packs in the Design Store are sold separately.")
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
            .task { await store.load() }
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
        if store.product != nil || !EntitlementManager.simulationAvailable {
            Button {
                Task { await store.buy() }
            } label: {
                Text("Buy Pro \(price)")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.isBusy)
        }
        if EntitlementManager.simulationAvailable {
            VStack(spacing: 6) {
                Button {
                    confirmTest = true
                } label: {
                    Text("Test Purchase \(price)")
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
