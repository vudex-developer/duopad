import Foundation

/// How an LCD looks. Kept apart from what it shows: any widget's data can
/// be drawn in any style.
public struct LCDStyle: Hashable, Sendable, Identifiable {
    public enum Face: String, Sendable {
        /// The bundled pixel font.
        case pixel
        case mono
        case rounded
        case serif
    }

    public enum Treatment: String, Sendable {
        case plain
        /// Large figures sit on dark split tiles, as on a flip clock.
        case tiles
        /// A dot grid over the whole display.
        case dots
    }

    public var id: String
    public var name: String
    public var background: String
    public var ink: String
    public var face: Face
    public var treatment: Treatment
    public var requiredEntitlement: WidgetEntitlement
}

public enum LCDStyles {
    public static let all: [LCDStyle] = [
        LCDStyle(id: "D01", name: "Retro Green LCD", background: "#A9C77E", ink: "#1C2614",
                 face: .pixel, treatment: .plain, requiredEntitlement: .free),
        LCDStyle(id: "D02", name: "Minimal Monochrome", background: "#D9D6CC", ink: "#2A2A28",
                 face: .mono, treatment: .plain, requiredEntitlement: .free),
        LCDStyle(id: "D03", name: "VUDEX OLED", background: "#07090C", ink: "#5FE3F2",
                 face: .rounded, treatment: .plain, requiredEntitlement: .free),
        LCDStyle(id: "D04", name: "Pearl Pink / Deep Plum", background: "#301E35", ink: "#F9D9EC",
                 face: .rounded, treatment: .plain, requiredEntitlement: .free),
        LCDStyle(id: "D05", name: "Amber VFD", background: "#140B04", ink: "#FFB347",
                 face: .pixel, treatment: .plain, requiredEntitlement: .pro),
        LCDStyle(id: "D06", name: "Analog Instrument", background: "#EFE7D6", ink: "#1B1A17",
                 face: .serif, treatment: .plain, requiredEntitlement: .pro),
        LCDStyle(id: "D07", name: "Flip Clock", background: "#1E1E1E", ink: "#F2EEE6",
                 face: .rounded, treatment: .tiles, requiredEntitlement: .pro),
        LCDStyle(id: "D08", name: "Dot Matrix Display", background: "#0C1208", ink: "#9BE24A",
                 face: .pixel, treatment: .dots, requiredEntitlement: .pro),
    ]

    private static let themeDefaults = [
        "retro-original": "D01", "minimal": "D02", "dark-soft-touch": "D03", "color-pop-pearl-pink": "D04",
    ]

    public static func style(_ id: String) -> LCDStyle? { all.first { $0.id == id } }

    /// The style a theme's LCD glass was rendered with.
    public static func defaultStyle(forTheme themeID: String) -> LCDStyle {
        style(themeDefaults[themeID] ?? "D01") ?? all[0]
    }

    /// A theme's own style is always free with that theme. The other three
    /// theme styles and the extra ones are Pro.
    public static func requirement(for style: LCDStyle, themeID: String) -> WidgetEntitlement {
        style.id == defaultStyle(forTheme: themeID).id ? .free : .pro
    }

    /// The style to draw: the chosen one if it exists and is allowed,
    /// otherwise the theme's own.
    public static func resolve(chosen: String?, themeID: String, entitlements: WidgetEntitlementSource) -> LCDStyle {
        let fallback = defaultStyle(forTheme: themeID)
        guard let chosen, let style = style(chosen),
              entitlements.allows(requirement(for: style, themeID: themeID)) else { return fallback }
        return style
    }
}
