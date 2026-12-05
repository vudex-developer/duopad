import Foundation

/// The three rendered screens every theme provides.
public enum DeckMode: String, Codable, CaseIterable, Sendable {
    /// Folded cover screen on its side: 4 x 2 keys.
    case pocket
    /// Half open, standing like a laptop: displays above, 4 x 3 keys below.
    case desk
    /// Fully open on its side: 5 x 4 keys, jog dial, two sliders.
    case full
}

public enum ThemeID {
    public static let retroOriginal = "retro-original"
    public static let minimal = "minimal"
    public static let darkSoftTouch = "dark-soft-touch"
    public static let colorPopPearlPink = "color-pop-pearl-pink"

    /// The theme every install has, and the fallback when another is missing.
    public static let fallback = retroOriginal
}

/// What a theme may light up. Material reflections are part of the
/// photographs; these flags are about effects the app adds on top.
public struct LightingPolicy: Codable, Equatable, Sendable {
    public var edgeGlow: Bool
    public var keycapGlow: Bool
    public var dialGlow: Bool
    public var sliderGlow: Bool
    public var pressGlow: Bool
    public var bloom: Bool
    public var materialHighlight: Bool
    public var contactShadow: Bool
    /// "flat-dot" or "led".
    public var statusIndicator: String

    public init(edgeGlow: Bool = false, keycapGlow: Bool = false, dialGlow: Bool = false,
                sliderGlow: Bool = false, pressGlow: Bool = false, bloom: Bool = false,
                materialHighlight: Bool = true, contactShadow: Bool = true,
                statusIndicator: String = "flat-dot") {
        self.edgeGlow = edgeGlow
        self.keycapGlow = keycapGlow
        self.dialGlow = dialGlow
        self.sliderGlow = sliderGlow
        self.pressGlow = pressGlow
        self.bloom = bloom
        self.materialHighlight = materialHighlight
        self.contactShadow = contactShadow
        self.statusIndicator = statusIndicator
    }

    /// No added light of any kind.
    public static let none = LightingPolicy()

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func flag(_ key: CodingKeys, _ fallback: Bool) -> Bool {
            (try? c.decodeIfPresent(Bool.self, forKey: key)) ?? fallback
        }
        edgeGlow = flag(.edgeGlow, false)
        keycapGlow = flag(.keycapGlow, false)
        dialGlow = flag(.dialGlow, false)
        sliderGlow = flag(.sliderGlow, false)
        pressGlow = flag(.pressGlow, false)
        bloom = flag(.bloom, false)
        materialHighlight = flag(.materialHighlight, true)
        contactShadow = flag(.contactShadow, true)
        statusIndicator = ((try? c.decodeIfPresent(String.self, forKey: .statusIndicator)) ?? nil) ?? "flat-dot"
    }
}

/// Where a theme's files are and what they are called.
///
/// A theme is one folder, `Themes/<themeId>/`, holding `theme.json` (this
/// manifest), the layout file, and the images. Image names are
/// `<mode>_<part>.png`, for example `desk_plate.png` or `full_cap_plain.png`.
public struct ThemeAssets: Codable, Equatable, Sendable {
    /// File name of the layout, without ".json".
    public var layout: String
    /// PostScript name of the bundled LCD font, or nil for the system
    /// monospaced face.
    public var lcdFont: String?
    /// Keycap sprites this theme has beyond "plain", "accent" and "go".
    ///
    /// A theme with tones colours its keys by position, as in its render:
    /// each key position in the layout names the tone it has. A theme
    /// without tones colours a key by what the key is (plain, accent, go).
    public var capTones: [String]
    /// For a theme with tones: which tone stands in for "plain", "accent"
    /// and "go" where a position names none.
    public var capAliases: [String: String]

    public init(layout: String = "layout", lcdFont: String? = nil, capTones: [String] = [],
                capAliases: [String: String] = [:]) {
        self.layout = layout
        self.lcdFont = lcdFont
        self.capTones = capTones
        self.capAliases = capAliases
    }

    /// The keycap sprite name part ("plain", "pink", ...) for a key.
    /// `slotTone` is the tone the layout gives the position, `emphasis` the
    /// key's own ("accent", "go" or nil).
    public func capArt(slotTone: String?, emphasis: String?) -> String {
        let own = emphasis ?? "plain"
        guard !capTones.isEmpty else { return own }
        if let slotTone, capTones.contains(slotTone) { return slotTone }
        return capAliases[own] ?? own
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        layout = try c.decodeIfPresent(String.self, forKey: .layout) ?? "layout"
        lcdFont = try c.decodeIfPresent(String.self, forKey: .lcdFont)
        capTones = try c.decodeIfPresent([String].self, forKey: .capTones) ?? []
        capAliases = try c.decodeIfPresent([String: String].self, forKey: .capAliases) ?? [:]
    }
}

/// One theme, as described by its `theme.json`.
public struct ThemeManifest: Codable, Equatable, Identifiable, Sendable {
    public var themeId: String
    public var themeName: String
    public var version: Int
    public var supportedModes: [DeckMode]
    public var assetManifest: ThemeAssets
    /// Named colours as "#RRGGBB". See `ThemePaletteKey` for the names the
    /// app reads. A theme may carry more.
    public var palette: [String: String]
    /// A word for the surface, such as "plastic", "satin" or "soft-touch".
    public var materialStyle: String
    /// Keycap states this theme has its own sprite for. A state that is not
    /// listed is shown by moving and shading the idle sprite.
    public var keycapStates: [String]
    /// LCD display style id, "D01" to "D08".
    public var lcdStyle: String
    public var dialStyle: String
    public var sliderStyle: String
    public var soundPack: String
    public var lightingPolicy: LightingPolicy
    /// "free", "pro", "pack:<id>" or "pro|pack:<id>". The entitlement
    /// manager reads this; the theme engine does not gate anything itself.
    public var requiredEntitlement: String

    public var id: String { themeId }

    public init(themeId: String, themeName: String, version: Int = 1,
                supportedModes: [DeckMode] = DeckMode.allCases,
                assetManifest: ThemeAssets = ThemeAssets(),
                palette: [String: String] = [:], materialStyle: String = "",
                keycapStates: [String] = ["idle"], lcdStyle: String = "D01",
                dialStyle: String = "", sliderStyle: String = "", soundPack: String = "",
                lightingPolicy: LightingPolicy = .none, requiredEntitlement: String = "free") {
        self.themeId = themeId
        self.themeName = themeName
        self.version = version
        self.supportedModes = supportedModes
        self.assetManifest = assetManifest
        self.palette = palette
        self.materialStyle = materialStyle
        self.keycapStates = keycapStates
        self.lcdStyle = lcdStyle
        self.dialStyle = dialStyle
        self.sliderStyle = sliderStyle
        self.soundPack = soundPack
        self.lightingPolicy = lightingPolicy
        self.requiredEntitlement = requiredEntitlement
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        themeId = try c.decode(String.self, forKey: .themeId)
        themeName = try c.decodeIfPresent(String.self, forKey: .themeName) ?? themeId
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        supportedModes = try c.decodeIfPresent([DeckMode].self, forKey: .supportedModes) ?? DeckMode.allCases
        assetManifest = try c.decodeIfPresent(ThemeAssets.self, forKey: .assetManifest) ?? ThemeAssets()
        palette = try c.decodeIfPresent([String: String].self, forKey: .palette) ?? [:]
        materialStyle = try c.decodeIfPresent(String.self, forKey: .materialStyle) ?? ""
        keycapStates = try c.decodeIfPresent([String].self, forKey: .keycapStates) ?? ["idle"]
        lcdStyle = try c.decodeIfPresent(String.self, forKey: .lcdStyle) ?? "D01"
        dialStyle = try c.decodeIfPresent(String.self, forKey: .dialStyle) ?? ""
        sliderStyle = try c.decodeIfPresent(String.self, forKey: .sliderStyle) ?? ""
        soundPack = try c.decodeIfPresent(String.self, forKey: .soundPack) ?? ""
        lightingPolicy = try c.decodeIfPresent(LightingPolicy.self, forKey: .lightingPolicy) ?? .none
        requiredEntitlement = try c.decodeIfPresent(String.self, forKey: .requiredEntitlement) ?? "free"
    }

    /// A palette colour, or the fallback when the theme does not name it.
    public func colour(_ key: ThemePaletteKey) -> String {
        palette[key.rawValue] ?? key.fallback
    }
}

/// The palette names the app reads. The fallbacks are the Retro Original
/// values, so a manifest that leaves one out still draws.
public enum ThemePaletteKey: String, CaseIterable, Sendable {
    /// The device body.
    case body
    case accent
    /// The light end of accent gradients such as the dial pointer.
    case accentLight
    /// LCD text and bars.
    case lcdInk
    case lcdBackground
    /// Keycap and panel lettering.
    case legend
    /// Lettering on a "go" keycap.
    case legendOnGo

    public var fallback: String {
        switch self {
        case .body: return "#EFE5D4"
        case .accent: return "#EE5A20"
        case .accentLight: return "#FF7A3A"
        case .lcdInk: return "#1C2614"
        case .lcdBackground: return "#A9B58C"
        case .legend: return "#1B1A17"
        case .legendOnGo: return "#F6EEDF"
        }
    }
}

/// The themes the app knows about, in the order they are offered.
public struct ThemeRegistry: Equatable, Sendable {
    public private(set) var themes: [ThemeManifest]

    public init(_ themes: [ThemeManifest] = []) {
        self.themes = []
        for theme in themes { register(theme) }
    }

    /// Adds a theme, or replaces the one with the same id in place.
    public mutating func register(_ theme: ThemeManifest) {
        if let index = themes.firstIndex(where: { $0.themeId == theme.themeId }) {
            themes[index] = theme
        } else {
            themes.append(theme)
        }
    }

    public func theme(_ id: String) -> ThemeManifest? {
        themes.first { $0.themeId == id }
    }

    /// The theme to show for a stored id: that theme if it is registered,
    /// else the fallback theme, else the first one.
    public func resolve(_ id: String?) -> ThemeManifest? {
        if let id, let theme = theme(id) { return theme }
        return theme(ThemeID.fallback) ?? themes.first
    }

    public static func decode(_ data: Data) throws -> ThemeManifest {
        try JSONDecoder().decode(ThemeManifest.self, from: data)
    }

    /// The four v0.4 themes in store order. Used to list themes whose
    /// artwork is not in this build yet; a bundled `theme.json` replaces
    /// the entry with the same id.
    public static let catalogue = ThemeRegistry([
        ThemeManifest(
            themeId: ThemeID.retroOriginal, themeName: "Retro Original",
            assetManifest: ThemeAssets(lcdFont: "VT323-Regular"),
            palette: Dictionary(uniqueKeysWithValues: ThemePaletteKey.allCases.map { ($0.rawValue, $0.fallback) }),
            materialStyle: "plastic", lcdStyle: "D01", dialStyle: "brushed-metal", sliderStyle: "retro",
            soundPack: "retro-mechanical",
            lightingPolicy: LightingPolicy(statusIndicator: "led"), requiredEntitlement: "free"),
        ThemeManifest(
            themeId: ThemeID.minimal, themeName: "Minimal",
            materialStyle: "matte", lcdStyle: "D02", dialStyle: "silver-aluminium", sliderStyle: "minimal",
            soundPack: "minimal-soft", requiredEntitlement: "pro"),
        ThemeManifest(
            themeId: ThemeID.darkSoftTouch, themeName: "Dark Soft Touch",
            materialStyle: "soft-touch", lcdStyle: "D03", dialStyle: "matte-black", sliderStyle: "dark",
            soundPack: "dark-soft-touch",
            lightingPolicy: LightingPolicy(statusIndicator: "led"), requiredEntitlement: "pro"),
        ThemeManifest(
            themeId: ThemeID.colorPopPearlPink, themeName: "Color Pop Pearl Pink",
            materialStyle: "satin", lcdStyle: "D04", dialStyle: "pearl-silver", sliderStyle: "color-pop",
            soundPack: "color-pop", lightingPolicy: .none, requiredEntitlement: "pro"),
    ])
}
