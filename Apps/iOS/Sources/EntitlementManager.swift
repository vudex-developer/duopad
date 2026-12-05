import Combine
import StoreKit
import SwiftUI
import DuoPadKit

/// The app's one answer to "may this be used?".
///
/// It combines three sources that are kept apart:
/// 1. purchases the App Store has verified (`ProStore`),
/// 2. test purchases from the prototype store (development builds only),
/// 3. the development plan preview.
///
/// Widgets, themes and features ask it through `allows` and `access`, or
/// pass `entitlements` (a plain value that conforms to `EntitlementChecking`)
/// to code in DuoPadKit. They never read a purchase flag of their own.
@MainActor
final class EntitlementManager: ObservableObject {
    /// Test purchases and the plan preview exist in development builds only.
    /// A build that ships trusts nothing but verified purchases.
    #if DEBUG
    static let simulationAvailable = true
    #else
    static let simulationAvailable = false
    #endif

    /// The Design Store opens in 1.2 (Global Release Plan v1.0, section 11).
    /// Release builds show no way into it and no mention of packs; DEBUG
    /// builds keep it for design review. Pack ownership stays in the model
    /// so it can return without a data change.
    #if DEBUG
    static let designStoreAvailable = true
    #else
    static let designStoreAvailable = false
    #endif

    /// Store items whose artwork or sound is in this build. The others can
    /// be looked at, bought and chosen, and take effect once they ship.
    static let installedItems = Set(DesignSelection.defaults.values).union([
        // The artwork of all four launch themes is in the app.
        "theme.minimal", "theme.dark-soft-touch", "theme.color-pop-pearl-pink",
    ])

    let store: ProStore
    let catalog = StoreCatalog.standard
    /// The launch period and the prices that follow it.
    let pricing = PricingPolicyStore()

    /// What the user may use right now. Feature checks read only this.
    @Published private(set) var entitlements = EntitlementSet.free
    /// Test purchases. Never read directly for a feature check.
    @Published private(set) var ledger = SimulatedLedger()
    /// The designs the user picked.
    @Published var selection = DesignSelection() {
        didSet { Self.save(selection, key: Keys.selection) }
    }
    /// Development: see the app as a free or a Pro user.
    @Published var planPreview = PlanPreview.actual {
        didSet {
            UserDefaults.standard.set(planPreview.rawValue, forKey: Keys.planPreview)
            recompute()
        }
    }
    /// Development: let every design be applied for review, owned or not.
    /// This changes what is drawn, never what is unlocked.
    @Published var designReview = false {
        didSet { UserDefaults.standard.set(designReview, forKey: Keys.designReview) }
    }
    /// The Pro offer the pad should show, if any.
    @Published var upgradePrompt: UpgradeTrigger?

    private var verified = EntitlementSet.free
    private var promptPolicy = UpgradePromptPolicy()
    private var bag = Set<AnyCancellable>()

    private enum Keys {
        static let ledger = "entitlement.simulatedLedger"
        static let selection = "design.selection"
        static let planPreview = "planPreview"
        static let designReview = "entitlement.designReview"
    }

    init(store: ProStore) {
        self.store = store
        if let saved: DesignSelection = Self.load(Keys.selection) { selection = saved }
        if Self.simulationAvailable {
            if let saved: SimulatedLedger = Self.load(Keys.ledger) { ledger = saved }
            planPreview = PlanPreview(rawValue: UserDefaults.standard.string(forKey: Keys.planPreview) ?? "") ?? .actual
            designReview = UserDefaults.standard.bool(forKey: Keys.designReview)
        }
        recompute()
        // Views that watch this object also follow the store's products,
        // messages and the pricing policy.
        store.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &bag)
        pricing.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &bag)
        // Pro and each design pack are separate App Store products, and
        // each is owned or not on its own.
        store.$ownedProductIDs
            .removeDuplicates()
            .sink { [weak self] owned in
                guard let self else { return }
                let packs = self.catalog.items
                    .filter { $0.availability == .purchase && owned.contains(ProStore.packProductID($0.id)) }
                    .map(\.id)
                self.verified = EntitlementSet(isPro: owned.contains(ProStore.productID), ownedPacks: Set(packs))
                self.recompute()
            }
            .store(in: &bag)
    }

    /// Checks the licence again. Called when the app comes to the front, so
    /// a refund, or a purchase made on another device, shows up.
    func refreshFromStore() async {
        await store.refresh()
        await pricing.refresh()
    }

    private func recompute() {
        let next = EntitlementResolver.resolve(
            verified: verified,
            simulated: Self.simulationAvailable ? ledger.device : nil,
            preview: Self.simulationAvailable ? planPreview : .actual)
        if next != entitlements { entitlements = next }
    }

    // MARK: Checks

    var isPro: Bool { entitlements.isPro }

    func access(_ requirement: Requirement) -> Access { entitlements.access(requirement) }
    func allows(_ requirement: Requirement) -> Bool { entitlements.allows(requirement) }
    func allows(_ feature: ProFeature) -> Bool { entitlements.allows(feature) }

    /// Checks, and offers Pro when Pro is what is missing. Returns whether
    /// the caller may go ahead. A missing design pack is not offered here:
    /// the Design Store is where packs are bought.
    @discardableResult
    func gate(_ requirement: Requirement, trigger: UpgradeTrigger,
              intent: UpgradePromptPolicy.Intent = .explicit) -> Bool {
        switch access(requirement) {
        case .allowed:
            return true
        case .needsPro, .needsProOrPack:
            requestUpgrade(trigger, intent: intent)
            return false
        case .needsPack:
            return false
        }
    }

    @discardableResult
    func gate(_ feature: ProFeature, trigger: UpgradeTrigger,
              intent: UpgradePromptPolicy.Intent = .explicit) -> Bool {
        gate(.pro, trigger: trigger, intent: intent)
    }

    /// Shows the Pro offer on the pad. Use `.passive` for anything that
    /// happens during ordinary use of the keys: it is shown once per launch.
    func requestUpgrade(_ trigger: UpgradeTrigger, intent: UpgradePromptPolicy.Intent = .explicit) {
        guard !isPro, promptPolicy.shouldPresent(trigger, intent: intent) else { return }
        upgradePrompt = trigger
    }

    // MARK: Designs

    /// Ownership as the drawing code should see it.
    var designChecker: EntitlementSet {
        guard Self.simulationAvailable, designReview else { return entitlements }
        return EntitlementSet(isPro: true, ownedPacks: Set(catalog.items.map(\.id)))
    }

    func mayApply(_ item: StoreItem) -> Bool { designChecker.allows(item.requirement) }

    func isInUse(_ item: StoreItem) -> Bool {
        selection.effectiveItem(item.kind, catalog: catalog, checker: designChecker)?.id == item.id
    }

    /// The theme the Theme Registry should draw.
    var activeThemeID: String { selection.effectiveThemeID(catalog: catalog, checker: designChecker) }

    /// Changes the look only. Keys, pages and widgets are left alone.
    @discardableResult
    func apply(_ item: StoreItem) -> Bool {
        guard mayApply(item) else { return false }
        selection.chosen[item.kind] = item.id
        return true
    }

    // MARK: Test purchases

    func simulateBuyPro() {
        guard Self.simulationAvailable else { return }
        ledger.buyPro()
        ledgerChanged()
    }

    func simulateBuy(_ item: StoreItem) {
        guard Self.simulationAvailable, item.availability == .purchase else { return }
        ledger.buy(pack: item.id)
        ledgerChanged()
    }

    /// As if the app had been deleted and installed again.
    func simulateForgetDevice() {
        ledger.forgetDevice()
        ledgerChanged()
    }

    func simulateReset() {
        ledger.reset()
        ledgerChanged()
    }

    private func ledgerChanged() {
        Self.save(ledger, key: Keys.ledger)
        recompute()
    }

    // MARK: Restore

    /// Restores App Store purchases, and test purchases in a development
    /// build. Returns a line to show the user.
    func restore() async -> String {
        let before = entitlements
        let reached = await store.restore()
        if Self.simulationAvailable, ledger.restore() { ledgerChanged() }
        recompute()
        if entitlements != before { return String(localized: "Your purchases are back.") }
        if !reached { return String(localized: "The App Store could not be reached. Try again in a moment.") }
        return entitlements == .free
            ? String(localized: "There is nothing to restore.")
            : String(localized: "Your purchases are already here.")
    }

    // MARK: Buying a design pack

    /// The App Store product for an item, once the App Store has returned it.
    func product(for item: StoreItem) -> Product? {
        item.availability == .purchase ? store.products[ProStore.packProductID(item.id)] : nil
    }

    func buy(_ item: StoreItem) async {
        guard item.availability == .purchase else { return }
        await store.buy(productID: ProStore.packProductID(item.id))
    }

    // MARK: Storage

    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }
}
