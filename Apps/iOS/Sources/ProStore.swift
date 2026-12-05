import StoreKit
import SwiftUI
import DuoPadKit

/// App Store purchases with StoreKit 2: the Pro licence and design packs.
/// All are non-consumable, bought once and kept.
///
/// Prices are never written in the app. They come from the App Store in the
/// buyer's own currency (`Product.displayPrice`).
///
/// Ownership is read from `Transaction.currentEntitlements`, which StoreKit
/// verifies against Apple's signature and keeps on the device, so a licence
/// is honoured offline and for good. A refunded or revoked purchase drops
/// out of that list and the licence goes with it.
@MainActor
final class ProStore: ObservableObject {
    // The only place the App Store product ids are written. They must match
    // App Store Connect and Apps/iOS/DuoPad.storekit. Expected to become
    // com.vudex.vudeck.pro.lifetime once the bundle id is confirmed; change
    // both lines and the .storekit file together.
    static let productID = "app.duopad.ios.pro"
    static let packProductIDPrefix = "app.duopad.ios.pack."

    /// The App Store product for a Design Store item sold on its own.
    static func packProductID(_ itemID: String) -> String { packProductIDPrefix + itemID }

    /// Verified, unrevoked purchases by product id.
    @Published private(set) var ownedProductIDs: Set<String> = []
    @Published private(set) var isPro = false
    /// Products the App Store returned, by product id.
    @Published private(set) var products: [String: Product] = [:]
    /// The storefront's country (ISO 3166-1 alpha-3), for the launch note.
    @Published private(set) var storefront: String?
    @Published private(set) var isBusy = false
    @Published var message: String?

    var product: Product? { products[Self.productID] }

    private let packProductIDs: [String]
    private var updates: Task<Void, Never>?

    init(catalog: StoreCatalog = .standard) {
        packProductIDs = catalog.items.filter { $0.availability == .purchase }.map { Self.packProductID($0.id) }
        updates = Task { [weak self] in
            // Purchases approved later, made on another device, or refunded.
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await load() }
    }

    deinit { updates?.cancel() }

    func load() async {
        let wanted = [Self.productID] + packProductIDs
        if !wanted.allSatisfy({ products[$0] != nil }),
           let loaded = try? await Product.products(for: wanted) {
            for product in loaded { products[product.id] = product }
        }
        storefront = await Storefront.current?.countryCode
        await refresh()
    }

    /// Reads what is owned. Called at launch, whenever the app comes to the
    /// front, and after every purchase, restore and transaction update.
    func refresh() async {
        var owned: Set<String> = []
        for await result in Transaction.currentEntitlements {
            // An entry that fails Apple's signature check is not counted.
            guard case .verified(let transaction) = result else { continue }
            guard transaction.revocationDate == nil, transaction.productType == .nonConsumable else { continue }
            owned.insert(transaction.productID)
        }
        if owned != ownedProductIDs { ownedProductIDs = owned }
        let pro = owned.contains(Self.productID)
        if pro != isPro { isPro = pro }
    }

    func buy() async { await buy(productID: Self.productID) }

    func buy(productID: String) async {
        guard let product = products[productID] else {
            message = String(localized: "Purchase details could not be loaded. Try again in a moment.")
            await load()
            return
        }
        isBusy = true
        defer { isBusy = false }
        message = nil
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refresh()
                } else {
                    message = String(localized: "The purchase could not be verified.")
                }
            case .pending:
                message = String(localized: "Waiting for approval. It unlocks by itself once approved.")
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = String(localized: "The purchase did not go through. \(error.localizedDescription)")
        }
    }

    /// Asks the App Store again for this account's purchases. Returns false
    /// when the App Store could not be reached.
    @discardableResult
    func restore() async -> Bool {
        isBusy = true
        defer { isBusy = false }
        var reached = true
        do {
            try await AppStore.sync()
        } catch {
            reached = false
        }
        await refresh()
        return reached
    }
}

/// Loads the launch period and the per-country prices that follow it.
///
/// Order of trust: a copy fetched from `remoteURL` (kept between launches),
/// then the file in the app. With no URL set, the bundled file is used and
/// the launch note still ends by itself on its end date.
@MainActor
final class PricingPolicyStore: ObservableObject {
    /// Where a newer policy is published. Not set until there is a site to
    /// host it; the same JSON as `Resources/Store/pricing_policy.json`.
    static let remoteURL: URL? = nil

    @Published private(set) var policy: PricingPolicy

    private static let cacheKey = "pricingPolicy.remote"

    init() {
        let bundled = Bundle.main.url(forResource: "pricing_policy", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap(PricingPolicy.decode) ?? .none
        let cached = UserDefaults.standard.data(forKey: Self.cacheKey).flatMap(PricingPolicy.decode)
        // A cached copy older than the bundled file's version is dropped.
        if let cached, cached.version >= bundled.version {
            policy = cached
        } else {
            policy = bundled
        }
    }

    func refresh() async {
        guard let url = Self.remoteURL else { return }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              data.count < 64 * 1024,
              let fresh = PricingPolicy.decode(data), fresh.version >= policy.version else { return }
        UserDefaults.standard.set(data, forKey: Self.cacheKey)
        if fresh != policy { policy = fresh }
    }
}
