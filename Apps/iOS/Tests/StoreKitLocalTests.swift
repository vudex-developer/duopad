import StoreKit
import StoreKitTest
import XCTest
import DuoPadKit
@testable import DuoPad

/// Local StoreKit tests against `DuoPad.storekit`. No App Store Connect
/// product and no payment are involved: StoreKit Test plays the App Store.
///
/// Run on a simulator or a connected phone:
///     xcodebuild test -scheme DuoPad -destination 'platform=iOS Simulator,name=<device>' -only-testing:DuoPadStoreTests
@MainActor
final class StoreKitLocalTests: XCTestCase {
    private var session: SKTestSession!

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "DuoPad")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        session.storefront = "USA"
    }

    override func tearDown() async throws {
        session.clearTransactions()
        session = nil
    }

    /// Waits for StoreKit's asynchronous updates to reach the store.
    private func wait(_ what: String, timeout: TimeInterval = 5, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(condition(), "Timed out waiting for: \(what)")
    }

    func testProLoadsWithTheLaunchPriceAsANonConsumable() async throws {
        let store = ProStore()
        await store.load()
        let product = try XCTUnwrap(store.product, "Pro did not load from DuoPad.storekit")
        XCTAssertEqual(product.id, ProStore.productID)
        XCTAssertEqual(product.type, .nonConsumable)
        XCTAssertEqual(product.price, Decimal(string: "19.99"))
        XCTAssertNil(product.subscription, "Pro must not be a subscription")
        XCTAssertFalse(store.isPro)
    }

    func testBuyingUnlocksProForGood() async throws {
        let store = ProStore()
        await store.load()
        await store.buy()
        XCTAssertTrue(store.isPro)
        XCTAssertTrue(store.ownedProductIDs.contains(ProStore.productID))

        // A new launch reads the licence again from StoreKit's verified list.
        let relaunched = ProStore()
        await relaunched.load()
        XCTAssertTrue(relaunched.isPro)
    }

    func testRestoreBringsBackAnEarlierPurchase() async throws {
        // Bought outside this run, as on another device or before a reinstall.
        _ = try await session.buyProduct(identifier: ProStore.productID, options: [])
        let store = ProStore()
        let reached = await store.restore()
        XCTAssertTrue(reached)
        XCTAssertTrue(store.isPro)
    }

    func testRefundTakesProAway() async throws {
        let store = ProStore()
        await store.load()
        await store.buy()
        XCTAssertTrue(store.isPro)

        let bought = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == ProStore.productID })
        try session.refundTransaction(identifier: bought.identifier)
        await wait("refund to reach the store") { !store.isPro }
    }

    func testNoTransactionsMeansFree() async throws {
        let store = ProStore()
        await store.load()
        await store.refresh()
        XCTAssertFalse(store.isPro)
        XCTAssertTrue(store.ownedProductIDs.isEmpty)
    }

    func testFailedPurchaseLeavesFreeAndSaysSo() async throws {
        session.failTransactionsEnabled = true
        let store = ProStore()
        await store.load()
        await store.buy()
        XCTAssertFalse(store.isPro)
        XCTAssertNotNil(store.message)
    }

    func testAskToBuyWaitsThenUnlocks() async throws {
        session.askToBuyEnabled = true
        let store = ProStore()
        await store.load()
        await store.buy()
        XCTAssertFalse(store.isPro)
        XCTAssertNotNil(store.message, "A pending purchase should say it is waiting")

        let pending = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == ProStore.productID })
        try session.approveAskToBuyTransaction(identifier: pending.identifier)
        await wait("approval to unlock Pro") { store.isPro }
    }

    func testProAndPacksAreOwnedApart() async throws {
        let pack = ProStore.packProductID("keycap.ceramic")
        _ = try await session.buyProduct(identifier: pack, options: [])
        let store = ProStore()
        await store.load()
        XCTAssertTrue(store.ownedProductIDs.contains(pack))
        XCTAssertFalse(store.isPro, "A design pack must not unlock Pro")
    }

    // MARK: Launch note against the real StoreKit price

    private var bundledPolicy: PricingPolicy {
        get throws {
            let url = try XCTUnwrap(Bundle(for: ProStore.self).url(forResource: "pricing_policy", withExtension: "json"))
            return try XCTUnwrap(PricingPolicy.decode(Data(contentsOf: url)))
        }
    }

    func testLaunchNoteShowsInTheUSAtTheLaunchPrice() async throws {
        let store = ProStore()
        await store.load()
        let product = try XCTUnwrap(store.product)
        XCTAssertEqual(store.storefront, "USA")
        let offer = try bundledPolicy.launchOffer(storefront: store.storefront, price: product.price,
                                                  currency: product.priceFormatStyle.currencyCode)
        XCTAssertEqual(offer?.priceAfter, Decimal(string: "29.99"))
    }

    func testOtherStorefrontsShowOnlyTheirOwnPrice() async throws {
        // No Korean prices are listed yet, so nothing can be checked there.
        session.storefront = "KOR"
        let store = ProStore()
        await store.load()
        let product = try XCTUnwrap(store.product)
        XCTAssertEqual(store.storefront, "KOR")
        XCTAssertNil(try bundledPolicy.launchOffer(storefront: store.storefront, price: product.price,
                                                   currency: product.priceFormatStyle.currencyCode))
    }
}
