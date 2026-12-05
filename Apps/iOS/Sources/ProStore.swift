import StoreKit
import SwiftUI

/// One-time Pro unlock (non-consumable) with StoreKit 2.
@MainActor
final class ProStore: ObservableObject {
    static let productID = "app.duopad.ios.pro"

    @Published private(set) var isPro = false
    @Published private(set) var product: Product?
    @Published private(set) var isBusy = false
    @Published var message: String?

    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await load() }
    }

    deinit { updates?.cancel() }

    func load() async {
        if product == nil {
            product = try? await Product.products(for: [Self.productID]).first
        }
        await refresh()
    }

    func refresh() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.productID, transaction.revocationDate == nil {
                owned = true
            }
        }
        isPro = owned
    }

    func buy() async {
        guard let product else {
            message = "Purchase details could not be loaded. Try again in a moment."
            await load()
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refresh()
                } else {
                    message = "The purchase could not be verified."
                }
            case .pending:
                message = "Waiting for approval. Pro unlocks by itself once approved."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = "The purchase did not go through. \(error.localizedDescription)"
        }
    }

    func restore() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await AppStore.sync()
        } catch {
            message = "Restore failed. \(error.localizedDescription)"
        }
        await refresh()
        if !isPro, message == nil { message = "There is no purchase to restore." }
    }
}

struct ProSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ProSheetContent(store: model.store) { dismiss() }
    }
}

private struct ProSheetContent: View {
    @ObservedObject var store: ProStore
    let close: () -> Void

    private let features: [(String, String, String)] = [
        ("rectangle.split.1x2.fill", "Desk layout", "Half open and standing: Mac status above, keys below"),
        ("square.grid.3x3.fill", "Full deck layout", "20 keys, a jog dial and faders across the inner screen"),
        ("gauge.with.dots.needle.67percent", "Status display", "Clock, front app, now playing and timer"),
        ("square.stack.3d.up.fill", "All keys and pages", "No limit on keys or pages"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Buy once and keep it. This is not a subscription.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    ForEach(features, id: \.1) { symbol, title, detail in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: symbol).font(.title3).frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title).font(.headline)
                                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }

                    if store.isPro {
                        Label("Pro is unlocked", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(.green)
                    } else {
                        Button {
                            Task { await store.buy() }
                        } label: {
                            Text(store.product.map { "Buy Pro \($0.displayPrice)" } ?? "Buy Pro")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.isBusy)

                        Button("Restore Purchase") { Task { await store.restore() } }
                            .frame(maxWidth: .infinity)
                            .disabled(store.isBusy)
                    }

                    if let message = store.message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(24)
            }
            .navigationTitle("DuoPad Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) }
            }
            .task { await store.load() }
            .onChange(of: store.isPro) { _, owned in
                if owned { close() }
            }
        }
    }
}
