import Foundation

/// How a store item is obtained.
public enum Availability: String, Codable, Sendable {
    /// Everyone has it from the start.
    case included
    /// Comes with the Pro licence.
    case pro
    /// Bought on its own. Pro does not include it.
    case purchase
}

public enum Pricing {
    /// Pro is bought once and kept. Regular price 29.99 US dollars, launch
    /// price 19.99 (the App Store converts both per country). The price
    /// charged is always the one set in the App Store; `proDisplay` is only
    /// for the prototype store, where no App Store product is loaded.
    public static let proRegularDisplay = "$29.99"
    public static let proLaunchDisplay = "$19.99"

    public static let proRegularUSD = Decimal(string: "29.99")!

    /// Whether the launch price is running. In US dollar storefronts the
    /// note also ends by itself when the App Store price reaches the regular
    /// price. Other currencies cannot be compared with the dollar figure, so
    /// there this switch ends it: set it to false in the next update after
    /// the price goes up.
    public static let launchPriceActive = true

    public static var proDisplay: String { launchPriceActive ? proLaunchDisplay : proRegularDisplay }

    /// The line under the price while the launch price runs, else nil.
    ///
    /// - Parameters:
    ///   - price: the App Store product's price, nil when no product is loaded.
    ///   - currencyCode: the product's currency, such as "USD".
    public static func launchNote(price: Decimal?, currencyCode: String?) -> String? {
        guard launchPriceActive else { return nil }
        guard let price, let currencyCode else {
            return "Launch price. Regular price \(proRegularDisplay)."
        }
        if currencyCode == "USD" {
            return price < proRegularUSD ? "Launch price. Regular price \(proRegularDisplay)." : nil
        }
        // No regular price is quoted in a currency it was not set in.
        return "Launch price for a limited time."
    }

    /// Design packs are priced in US cents, between 1.99 and 4.99 dollars.
    public static let packRangeUSDCents = 199...499

    public static func usd(cents: Int) -> String {
        let rest = cents % 100
        return "$\(cents / 100)." + (rest < 10 ? "0\(rest)" : "\(rest)")
    }
}

/// One thing on a shelf of the Design Store.
public struct StoreItem: Codable, Hashable, Identifiable, Sendable {
    /// "theme.minimal". Also the id recorded in `EntitlementSet.ownedPacks`.
    public var id: String
    public var kind: PackKind
    /// The id the engine that draws or plays it knows it by: a theme id
    /// ("minimal"), an LCD style id ("D05"), and so on.
    public var contentID: String
    public var name: String
    public var tagline: String
    public var availability: Availability
    /// Only for items bought on their own.
    public var priceUSDCents: Int?
    /// A few "#RRGGBB" colours that stand for the item where there is no picture yet.
    public var swatch: [String]

    public init(id: String, kind: PackKind, contentID: String, name: String, tagline: String,
                availability: Availability, priceUSDCents: Int? = nil, swatch: [String] = []) {
        self.id = id
        self.kind = kind
        self.contentID = contentID
        self.name = name
        self.tagline = tagline
        self.availability = availability
        self.priceUSDCents = availability == .purchase ? priceUSDCents : nil
        self.swatch = swatch
    }

    public var requirement: Requirement {
        switch availability {
        case .included: return .free
        case .pro: return .pro
        case .purchase: return .pack(id)
        }
    }
}

public struct StoreCatalog: Codable, Equatable, Sendable {
    public var items: [StoreItem]

    public init(items: [StoreItem]) { self.items = items }

    public func items(of kind: PackKind) -> [StoreItem] { items.filter { $0.kind == kind } }

    public func item(id: String) -> StoreItem? { items.first { $0.id == id } }

    public func item(kind: PackKind, contentID: String) -> StoreItem? {
        items.first { $0.kind == kind && $0.contentID == contentID }
    }

    /// What a theme manifest's `requiredEntitlement` should be. A theme the
    /// catalog does not list is treated as Pro, so nothing new is given away
    /// by accident.
    public func requirement(forTheme themeID: String) -> Requirement {
        item(kind: .theme, contentID: themeID)?.requirement ?? .pro
    }
}

// MARK: - The launch catalog

public extension StoreCatalog {
    /// Which of the four launch themes is free, part of Pro, or sold on its
    /// own (decided 2026-12-05: Retro free, the other three with Pro). To
    /// change it, change a line here and nothing else.
    static let themeAvailability: [String: Availability] = [
        "retro-original": .included,
        "minimal": .pro,
        "dark-soft-touch": .pro,
        "color-pop-pearl-pink": .pro,
    ]

    /// Pack prices by kind, in US cents (decided 2026-12-05). A theme's
    /// price applies only if `themeAvailability` sells it on its own.
    static let packPriceUSDCents: [PackKind: Int] = [
        .theme: 499, .keycap: 299, .lcd: 299, .dial: 199, .sound: 199, .preset: 199,
    ]

    private static func theme(_ id: String, _ name: String, _ tagline: String, _ swatch: [String]) -> StoreItem {
        StoreItem(id: "theme.\(id)", kind: .theme, contentID: id, name: name, tagline: tagline,
                  availability: themeAvailability[id] ?? .pro, priceUSDCents: packPriceUSDCents[.theme], swatch: swatch)
    }

    private static func pack(_ kind: PackKind, _ slug: String, _ name: String, _ tagline: String,
                             _ swatch: [String], included: Bool = false, contentID: String? = nil) -> StoreItem {
        StoreItem(id: "\(kind.rawValue).\(slug)", kind: kind, contentID: contentID ?? slug, name: name,
                  tagline: tagline, availability: included ? .included : .purchase,
                  priceUSDCents: packPriceUSDCents[kind], swatch: swatch)
    }

    static let standard = StoreCatalog(items: [
        // Theme Collection
        theme("retro-original", "Retro Original", "Classic analog electronics",
              ["#E9E1CF", "#E8742C", "#6F7A4E", "#2F3A22"]),
        theme("minimal", "Minimal", "Less, but better",
              ["#F2EEE7", "#D9CDBB", "#A9A39B", "#C9CCCF"]),
        theme("dark-soft-touch", "Dark Soft Touch", "Studio gear in matte charcoal",
              ["#2A2C30", "#111214", "#3B82F6", "#D946A8"]),
        theme("color-pop-pearl-pink", "Color Pop Pearl Pink", "Playful, pretty and premium",
              ["#F8E7ED", "#F1A3C6", "#D7B7ED", "#B4E0DC"]),

        // Keycap Collection
        pack(.keycap, "retro-plastic", "Retro Plastic", "The caps the deck ships with",
             ["#6F7A4E", "#E8742C", "#E9E1CF"], included: true),
        pack(.keycap, "mechanical", "Mechanical", "Tall sculpted caps", ["#3A3D42", "#8B9098", "#D8DADD"]),
        pack(.keycap, "soft-touch", "Soft Touch", "Matte rubberised finish", ["#1B1C1F", "#2E3035", "#4A4D54"]),
        pack(.keycap, "transparent", "Transparent", "Clear caps over the housing", ["#DDE8EE", "#B7CBD6", "#F4F8FA"]),
        pack(.keycap, "ceramic", "Ceramic", "Glazed, cool to the eye", ["#F6F3EE", "#E4DED4", "#CFC7BA"]),
        pack(.keycap, "metal", "Metal", "Machined aluminium", ["#C9CCCF", "#9CA1A7", "#6E737A"]),

        // LCD Collection
        pack(.lcd, "retro-lcd", "Retro LCD", "Green monochrome", ["#2F3A22", "#9BD46A"],
             included: true, contentID: "D01"),
        pack(.lcd, "oled", "OLED", "True black, crisp type", ["#000000", "#5AD8FF"], contentID: "D03"),
        pack(.lcd, "amber-vfd", "Amber VFD", "Warm vacuum-tube glow", ["#1A1208", "#FFB23E"], contentID: "D05"),
        pack(.lcd, "pixel-display", "Pixel Display", "Dot matrix", ["#15181A", "#E6E9EA"], contentID: "D08"),
        pack(.lcd, "analog-instrument", "Analog Instrument", "Dials and needles", ["#EFE7D3", "#2B2B2B"],
             contentID: "D06"),
        pack(.lcd, "flip-clock", "Flip Clock", "Split-flap numerals", ["#1C1C1E", "#F2F2F2"], contentID: "D07"),

        // Dial Collection
        pack(.dial, "brushed-metal", "Brushed Metal", "The dial the deck ships with",
             ["#B9BDC1", "#878C92"], included: true),
        pack(.dial, "matte-black", "Matte Black", "Quiet and precise", ["#1D1E21", "#3A3C40"]),
        pack(.dial, "pearl-silver", "Pearl Silver", "Soft satin sheen", ["#E7E4EA", "#C4BFCB"]),
        pack(.dial, "retro-knob", "Retro Knob", "Chunky bakelite", ["#5A3B26", "#E8742C"]),

        // Sound Collection
        pack(.sound, "mechanical-click", "Mechanical Click", "The click the deck ships with",
             ["#6F7A4E", "#2F3A22"], included: true),
        pack(.sound, "vintage-switch", "Vintage Switch", "A firm toggle snap", ["#8A5A2B", "#E9E1CF"]),
        pack(.sound, "soft-pop", "Soft Pop", "Light and bright", ["#F1A3C6", "#FFF4F7"]),
        pack(.sound, "studio-click", "Studio Click", "Low and exact", ["#111214", "#3B82F6"]),

        // Creator Preset Pack
        pack(.preset, "creator", "Creator Presets", "Ready-made key layouts for creative apps",
             ["#2A2C30", "#E8742C", "#3B82F6"]),
    ])
}

// MARK: - What is applied

/// The designs in use. Saved on the phone and kept across theme changes,
/// purchases and restores. Key and widget settings live elsewhere and are
/// never touched by a change here.
public struct DesignSelection: Codable, Equatable, Sendable {
    /// Store item ids by kind.
    public var chosen: [PackKind: String]

    public init(chosen: [PackKind: String] = [:]) { self.chosen = chosen }

    public static let defaults: [PackKind: String] = [
        .theme: "theme.retro-original",
        .keycap: "keycap.retro-plastic",
        .lcd: "lcd.retro-lcd",
        .dial: "dial.brushed-metal",
        .sound: "sound.mechanical-click",
    ]

    /// What the user picked, whether or not they may use it right now.
    public func chosenItemID(_ kind: PackKind) -> String? { chosen[kind] ?? Self.defaults[kind] }

    /// The chosen theme's id for the Theme Registry, before any ownership check.
    public var themeID: String {
        get { (chosen[.theme] ?? Self.defaults[.theme] ?? "theme.retro-original").replacingOccurrences(of: "theme.", with: "") }
        set { chosen[.theme] = "theme.\(newValue)" }
    }

    /// What to draw. A pick that is no longer owned (a refund, a preview
    /// that ended) falls back to the default but stays saved, so it returns
    /// by itself when the entitlement does.
    public func effectiveItem(_ kind: PackKind, catalog: StoreCatalog = .standard,
                              checker: EntitlementChecking) -> StoreItem? {
        if let id = chosen[kind], let item = catalog.item(id: id), checker.allows(item.requirement) {
            return item
        }
        return Self.defaults[kind].flatMap { catalog.item(id: $0) }
    }

    /// The theme id for the Theme Registry.
    public func effectiveThemeID(catalog: StoreCatalog = .standard, checker: EntitlementChecking) -> String {
        effectiveItem(.theme, catalog: catalog, checker: checker)?.contentID ?? "retro-original"
    }
}
