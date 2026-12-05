import Foundation

// The Entitlement Manager's data model. Licence (Free or Pro) and content
// ownership (design packs) are kept apart: buying Pro does not hand over
// every pack, and buying a pack does not unlock a Pro feature.

/// The kinds of design content the store sells.
public enum PackKind: String, Codable, CaseIterable, Sendable {
    case theme, keycap, lcd, dial, sound, preset
}

/// What one person owns: the Pro licence, and any packs bought on their own.
public struct EntitlementSet: Codable, Equatable, Sendable {
    public var isPro: Bool
    /// Store item ids, such as "theme.minimal".
    public var ownedPacks: Set<String>

    public init(isPro: Bool = false, ownedPacks: Set<String> = []) {
        self.isPro = isPro
        self.ownedPacks = ownedPacks
    }

    public static let free = EntitlementSet()

    public func union(_ other: EntitlementSet) -> EntitlementSet {
        EntitlementSet(isPro: isPro || other.isPro, ownedPacks: ownedPacks.union(other.ownedPacks))
    }
}

/// What a widget, a feature or a design needs before it can be used.
///
/// In a manifest (theme, widget registry) it is one string:
/// `"free"`, `"pro"`, `"pack:<item id>"` or `"pro|pack:<item id>"`.
public enum Requirement: Hashable, Sendable {
    /// Everyone has it.
    case free
    /// Part of the Pro licence.
    case pro
    /// Sold on its own. Pro does not include it.
    case pack(String)
    /// Comes with Pro, and can also be bought on its own.
    case proOrPack(String)
}

extension Requirement: Codable {
    public init?(string: String) {
        if string == "free" { self = .free; return }
        if string == "pro" { self = .pro; return }
        if string.hasPrefix("pro|pack:") {
            let id = String(string.dropFirst("pro|pack:".count))
            guard !id.isEmpty else { return nil }
            self = .proOrPack(id)
            return
        }
        if string.hasPrefix("pack:") {
            let id = String(string.dropFirst("pack:".count))
            guard !id.isEmpty else { return nil }
            self = .pack(id)
            return
        }
        return nil
    }

    public var string: String {
        switch self {
        case .free: return "free"
        case .pro: return "pro"
        case .pack(let id): return "pack:\(id)"
        case .proOrPack(let id): return "pro|pack:\(id)"
        }
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let value = Requirement(string: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "Unknown requirement \(text)"))
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

/// The features Pro adds. All of them need the Pro licence and nothing else.
public enum ProFeature: String, Codable, CaseIterable, Sendable {
    case unlimitedCustomKeys
    case extraProfiles
    case extraPages
    case macros
    case widgetSelection
    case widgetEditing
    case lcdStyles
    case systemMonitor
    case calendar
    case focusTimer
    case renderMonitor
    case autoSwitch
}

/// The answer to "may this be used?", with what is missing when it may not.
public enum Access: Equatable, Sendable {
    case allowed
    case needsPro
    case needsPack(String)
    /// Either Pro or the named pack would do.
    case needsProOrPack(String)

    public var isAllowed: Bool { self == .allowed }
}

/// What the free plan includes, in one place.
public enum FreeLimits {
    /// Keys the user has set up themselves. The built-in keys do not count,
    /// and neither does the number of keys a screen shows.
    public static let customKeys = 6
    /// Pages beyond the built-in ones.
    public static let extraPages = 0
    /// Profiles beyond the built-in one.
    public static let extraProfiles = 0
}

/// The one interface the rest of the app asks. Widgets, themes and features
/// each pass what they need and get a yes or no.
public protocol EntitlementChecking {
    var entitlements: EntitlementSet { get }
}

public extension EntitlementChecking {
    func access(_ requirement: Requirement) -> Access {
        let owned = entitlements
        switch requirement {
        case .free:
            return .allowed
        case .pro:
            return owned.isPro ? .allowed : .needsPro
        case .pack(let id):
            return owned.ownedPacks.contains(id) ? .allowed : .needsPack(id)
        case .proOrPack(let id):
            return owned.isPro || owned.ownedPacks.contains(id) ? .allowed : .needsProOrPack(id)
        }
    }

    func allows(_ requirement: Requirement) -> Bool { access(requirement).isAllowed }

    func allows(_ feature: ProFeature) -> Bool { entitlements.isPro }

    /// nil means no limit.
    var customKeyLimit: Int? { entitlements.isPro ? nil : FreeLimits.customKeys }
    var extraPageLimit: Int? { entitlements.isPro ? nil : FreeLimits.extraPages }
    var extraProfileLimit: Int? { entitlements.isPro ? nil : FreeLimits.extraProfiles }
}

extension EntitlementSet: EntitlementChecking {
    public var entitlements: EntitlementSet { self }
}

// MARK: - Upgrade prompts

/// The moments that may offer Pro. Nothing else does.
public enum UpgradeTrigger: String, Codable, CaseIterable, Identifiable, Sendable {
    case proWidget
    case lcdStyle
    case keyLimit
    case extraProfile
    case extraPage
    case macro
    case premiumTheme
    case autoSwitch
    /// Opened from Settings by the user.
    case browse

    public var id: String { rawValue }
}

/// Keeps the offer from getting in the way.
///
/// An offer the user asked for (they tapped Apply on a Pro widget, chose a
/// premium theme, opened Pro from Settings) is always shown. An offer that
/// comes from ordinary use of the pad, such as tapping a locked key, is
/// shown once per launch and then stays quiet.
public struct UpgradePromptPolicy: Equatable, Sendable {
    public enum Intent: Sendable { case explicit, passive }

    public private(set) var passiveShown = false

    public init() {}

    public mutating func shouldPresent(_ trigger: UpgradeTrigger, intent: Intent) -> Bool {
        switch intent {
        case .explicit:
            return true
        case .passive:
            if passiveShown { return false }
            passiveShown = true
            return true
        }
    }
}

// MARK: - Sources of entitlement

/// A development aid that shows the app as a free or a Pro user would see
/// it. It is not an entitlement and is never saved as one.
public enum PlanPreview: String, Codable, CaseIterable, Sendable {
    case actual = ""
    case free
    case pro
}

/// Test purchases for the prototype store. No money moves.
///
/// `account` stands in for what the store remembers about the buyer, and
/// `device` for what this install knows. Forgetting the device and then
/// restoring walks the same path a reinstall does.
public struct SimulatedLedger: Codable, Equatable, Sendable {
    public private(set) var account: EntitlementSet
    public private(set) var device: EntitlementSet

    public init() {
        account = .free
        device = .free
    }

    public mutating func buyPro() {
        account.isPro = true
        device.isPro = true
    }

    public mutating func buy(pack id: String) {
        account.ownedPacks.insert(id)
        device.ownedPacks.insert(id)
    }

    /// As if the app had been deleted and installed again.
    public mutating func forgetDevice() { device = .free }

    /// Returns true when something came back.
    @discardableResult
    public mutating func restore() -> Bool {
        let before = device
        device = device.union(account)
        return device != before
    }

    /// Clears everything, the remembered purchases too.
    public mutating func reset() { self = SimulatedLedger() }
}

public enum EntitlementResolver {
    /// - Parameters:
    ///   - verified: what the platform's purchase verification says is owned.
    ///   - simulated: test purchases. Pass nil in a build that ships: local
    ///     test values are never trusted there.
    ///   - preview: the development plan preview.
    public static func resolve(verified: EntitlementSet, simulated: EntitlementSet?,
                               preview: PlanPreview = .actual) -> EntitlementSet {
        var result = verified
        if let simulated { result = result.union(simulated) }
        switch preview {
        case .actual: break
        case .free: result = .free
        case .pro: result.isPro = true
        }
        return result
    }
}
