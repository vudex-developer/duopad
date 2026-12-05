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
