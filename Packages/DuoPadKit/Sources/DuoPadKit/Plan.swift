import Foundation

/// Free and Pro limits in one place. During the TestFlight beta everything is unlocked.
public struct PlanLimits: Equatable, Sendable {
    public var isPro: Bool

    public init(isPro: Bool) { self.isPro = isPro }

    /// Free: cover-screen layout, first six keys of the first page.
    public static let freeKeyCount = 6

    public func allows(_ posture: Posture) -> Bool {
        isPro || posture == .cover
    }

    public var showsTiles: Bool { isPro }

    public func visiblePages(_ deck: PadDeck) -> [PadPage] {
        if isPro { return deck.pages }
        guard var first = deck.pages.first else { return [] }
        first.keys = Array(first.keys.prefix(Self.freeKeyCount))
        return [first]
    }

    /// Free users always get the cover layout, whatever the device is doing.
    public func effectivePosture(_ posture: Posture) -> Posture {
        allows(posture) ? posture : .cover
    }
}
