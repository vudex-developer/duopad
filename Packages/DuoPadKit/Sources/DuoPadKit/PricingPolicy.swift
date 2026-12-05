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
    /// nil means no end date has been set.
    public var launchEndsAt: Date?
    /// The price after the launch period, by App Store storefront
    /// (ISO 3166-1 alpha-3, such as "USA", "KOR", "JPN"). These must match
    /// what is scheduled in App Store Connect.
    public var regularPrices: [String: RegionalPrice]

    public init(version: Int = 1, launchStartsAt: Date? = nil, launchEndsAt: Date? = nil,
                regularPrices: [String: RegionalPrice] = [:]) {
        self.version = version
        self.launchStartsAt = launchStartsAt
        self.launchEndsAt = launchEndsAt
        self.regularPrices = regularPrices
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
    /// When the launch price ends, if a date is set.
    public var endsAt: Date?
    /// The price afterwards in the buyer's own currency, if known.
    public var priceAfter: Decimal?

    public init(endsAt: Date?, priceAfter: Decimal?) {
        self.endsAt = endsAt
        self.priceAfter = priceAfter
    }
}

public extension PricingPolicy {
    /// The launch offer to show next to a price loaded from the App Store,
    /// or nil when nothing should be said.
    ///
    /// The note ends by itself, in every country, in either of two ways:
    /// the end date passes, or the App Store price reaches the price listed
    /// for that country. A note that could do neither is never shown.
    ///
    /// - Parameters:
    ///   - storefront: the App Store storefront's country code (alpha-3).
    ///   - price: the product's current App Store price.
    ///   - currency: the currency of that price.
    func launchOffer(storefront: String?, price: Decimal, currency: String, now: Date = Date()) -> LaunchOffer? {
        if let start = launchStartsAt, now < start { return nil }
        if let end = launchEndsAt, now >= end { return nil }

        var priceAfter: Decimal?
        if let storefront, let regional = regularPrices[storefront],
           regional.currency == currency, let amount = regional.decimal {
            // The App Store price is already the regular price: the launch
            // period is over there, whatever the date says.
            if price >= amount { return nil }
            priceAfter = amount
        }
        // Without a date and without a price to compare, nothing would end the note.
        if launchEndsAt == nil, priceAfter == nil { return nil }
        return LaunchOffer(endsAt: launchEndsAt, priceAfter: priceAfter)
    }
}
