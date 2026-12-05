import Foundation

/// What the plan shows on the pad.
///
/// Free includes every screen (Pocket, Desk, Full Deck), every page and
/// every built-in key. What Free limits is the number of keys the user has
/// set up themselves: see `CustomKeys`.
public struct PlanLimits: Equatable, Sendable {
    public var isPro: Bool

    public init(isPro: Bool) { self.isPro = isPro }

    public init(_ entitlements: EntitlementSet) { isPro = entitlements.isPro }

    public func allows(_ posture: Posture) -> Bool { true }

    /// The clock, the meter and the basic status display are free.
    public var showsTiles: Bool { true }

    public func visiblePages(_ deck: PadDeck) -> [PadPage] { deck.pages }

    public func effectivePosture(_ posture: Posture) -> Posture { posture }
}

extension PlanLimits: EntitlementChecking {
    public var entitlements: EntitlementSet { EntitlementSet(isPro: isPro) }
}

/// Which keys count as user-defined, and which of them the plan covers.
///
/// A key is user-defined when it is not one of the built-in keys, or when
/// it is a built-in key whose action was changed. Renaming, reordering or
/// deleting built-in keys does not use up a slot.
public enum CustomKeys {
    /// In deck order: page by page, top to bottom.
    public static func ids(in deck: BoundDeck, baseline: BoundDeck = DefaultDeck.mac) -> [String] {
        var builtIn: [String: KeyAction] = [:]
        for page in baseline.pages {
            for binding in page.bindings { builtIn[binding.id] = binding.action }
        }
        var result: [String] = []
        for page in deck.pages {
            for binding in page.bindings where builtIn[binding.id] != binding.action {
                result.append(binding.id)
            }
        }
        return result
    }

    public static func count(in deck: BoundDeck, baseline: BoundDeck = DefaultDeck.mac) -> Int {
        ids(in: deck, baseline: baseline).count
    }

    /// User-defined keys past the limit. They stay in the deck, drawn as
    /// locked, and work again as soon as the limit is lifted.
    public static func lockedIDs(in deck: BoundDeck, baseline: BoundDeck = DefaultDeck.mac,
                                 limit: Int?) -> Set<String> {
        guard let limit else { return [] }
        return Set(ids(in: deck, baseline: baseline).dropFirst(max(0, limit)))
    }

    /// Whether one more key may become user-defined.
    public static func canAdd(to deck: BoundDeck, baseline: BoundDeck = DefaultDeck.mac, limit: Int?) -> Bool {
        guard let limit else { return true }
        return count(in: deck, baseline: baseline) < limit
    }

    /// Whether replacing `old` with `new` is within the limit. A change that
    /// does not add a user-defined key is always allowed, so a deck already
    /// over the limit can still be tidied up.
    public static func permits(_ new: BoundDeck, replacing old: BoundDeck,
                               baseline: BoundDeck = DefaultDeck.mac, limit: Int?) -> Bool {
        guard let limit else { return true }
        let after = count(in: new, baseline: baseline)
        return after <= limit || after <= count(in: old, baseline: baseline)
    }
}
