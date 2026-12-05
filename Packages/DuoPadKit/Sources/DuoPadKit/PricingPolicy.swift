import Foundation

/// The launch period and the price that follows it, kept apart from code.
///
/// The price a buyer pays is never in here: it always comes from the App
/// Store. This file only knows when the launch period runs and what the
/// price becomes afterwards in each country, so the purchase screen can say
/// so. It ships as `pricing_policy.json` and can be replaced from a URL
/// without an app update.
public struct PricingPolicy: Codable, Equatable, Sendable {
    public struct RegionalPrice: Codable, Equatable, Sendable {
        /// A decimal as text, such as "29.99", so no rounding creeps in.
        public var amount: String
        /// ISO 4217, such as "USD".
        public var currency: String

        public init(amount: String, currency: String) {
            self.amount = amount
            self.currency = currency
        }

        public var decimal: Decimal? { Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX")) }
    }

    public var version: Int
    /// nil means the period has no set start: it is running already.
    public var launchStartsAt: Date?
    /// nil means the end follows from `launchStartsAt` and `launchDays`,
    /// or that no end has been set.
    public var launchEndsAt: Date?
    /// How long the launch period runs from `launchStartsAt` when no end
    /// date is written. The plan's default is 30 days from release.
    public var launchDays: Int?
    /// The launch price, by App Store storefront (ISO 3166-1 alpha-3, such
    /// as "USA", "KOR", "JPN"), exactly as scheduled in App Store Connect.
    /// The note is shown only where the App Store price equals this.
    public var launchPrices: [String: RegionalPrice]
    /// The price after the launch period, by storefront. These must match
    /// what is scheduled in App Store Connect.
    public var regularPrices: [String: RegionalPrice]

    public init(version: Int = 1, launchStartsAt: Date? = nil, launchEndsAt: Date? = nil,
                launchDays: Int? = nil, launchPrices: [String: RegionalPrice] = [:],
                regularPrices: [String: RegionalPrice] = [:]) {
        self.version = version
        self.launchStartsAt = launchStartsAt
        self.launchEndsAt = launchEndsAt
        self.launchDays = launchDays
        self.launchPrices = launchPrices
        self.regularPrices = regularPrices
    }

    private enum CodingKeys: String, CodingKey {
        case version, launchStartsAt, launchEndsAt, launchDays, launchPrices, regularPrices
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        launchStartsAt = try c.decodeIfPresent(Date.self, forKey: .launchStartsAt)
        launchEndsAt = try c.decodeIfPresent(Date.self, forKey: .launchEndsAt)
        launchDays = try c.decodeIfPresent(Int.self, forKey: .launchDays)
        launchPrices = try c.decodeIfPresent([String: RegionalPrice].self, forKey: .launchPrices) ?? [:]
        regularPrices = try c.decodeIfPresent([String: RegionalPrice].self, forKey: .regularPrices) ?? [:]
    }

    /// When the launch period ends: the written date, or the start plus
    /// `launchDays`. nil when neither is known.
    public var launchEnd: Date? {
        if let launchEndsAt { return launchEndsAt }
        guard let launchStartsAt, let launchDays, launchDays > 0 else { return nil }
        return launchStartsAt.addingTimeInterval(TimeInterval(launchDays) * 86_400)
    }

    /// Used when the bundled file cannot be read. It shows no launch note.
    public static let none = PricingPolicy()

    public static func decode(_ data: Data) -> PricingPolicy? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(PricingPolicy.self, from: data)
    }

    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(self)
    }
}

/// What the purchase screen may say about the launch price.
public struct LaunchOffer: Equatable, Sendable {
    /// When the launch price ends, if a date is known.
    public var endsAt: Date?
    /// The price afterwards in the buyer's own currency.
    public var priceAfter: Decimal

    public init(endsAt: Date?, priceAfter: Decimal) {
        self.endsAt = endsAt
        self.priceAfter = priceAfter
    }
}

public extension PricingPolicy {
    /// The launch offer to show next to a price loaded from the App Store,
    /// or nil when only that price should be shown.
    ///
    /// The note is shown only when it can be checked against the App Store
    /// in the buyer's own storefront: both a launch price and a regular
    /// price are listed for that storefront in the buyer's currency, and
    /// the App Store price equals the listed launch price. A US dollar
    /// figure is never used for another storefront. Anything that does not
    /// match, or cannot be checked, shows the App Store price alone.
    ///
    /// The note ends by itself, without an app update, when the end date
    /// passes or when the App Store price changes from the launch price.
    ///
    /// - Parameters:
    ///   - storefront: the App Store storefront's country code (alpha-3).
    ///   - price: the product's current App Store price.
    ///   - currency: the currency of that price.
    func launchOffer(storefront: String?, price: Decimal, currency: String, now: Date = Date()) -> LaunchOffer? {
        if let start = launchStartsAt, now < start { return nil }
        if let end = launchEnd, now >= end { return nil }
        guard let storefront,
              let launch = launchPrices[storefront], launch.currency == currency,
              let regular = regularPrices[storefront], regular.currency == currency,
              let launchAmount = launch.decimal, let regularAmount = regular.decimal,
              launchAmount < regularAmount,
              price == launchAmount else { return nil }
        return LaunchOffer(endsAt: launchEnd, priceAfter: regularAmount)
    }
}
