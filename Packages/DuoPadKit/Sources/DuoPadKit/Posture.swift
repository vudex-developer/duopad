import Foundation

/// Hinge state as reported by the OS. `nil` at call sites means the device
/// has no hinge (a regular iPhone or an iPad).
public enum HingeStatus: String, Codable, Sendable {
    case closed, partiallyOpen, fullyOpen
}

/// How the pad is laid out.
public enum Posture: String, Codable, CaseIterable, Sendable {
    /// Folded, cover screen: a few favourite keys.
    case cover
    /// Half folded and standing: status tiles on the upper half, keys on the lower half.
    case tabletop
    /// Fully open: the whole inner screen is keys, a jog dial and faders.
    case flat
}

public struct GridSpec: Equatable, Sendable {
    public var columns: Int
    public var rows: Int
    public var capacity: Int { columns * rows }

    public init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }
}

public enum PostureResolver {
    /// Widths below this are treated as a phone-sized (compact) canvas.
    /// The Duo cover screen is 466pt wide and the inner screen 669pt.
    public static let compactWidthLimit: Double = 560

    /// Layout follows the size the app was actually given. The hinge only
    /// switches between tabletop and flat on a canvas that is already large,
    /// which is how Apple asks the hinge API to be used.
    public static func resolve(hinge: HingeStatus?, width: Double, height: Double) -> Posture {
        let shortSide = min(width, height)
        if shortSide < compactWidthLimit { return .cover }
        if hinge == .partiallyOpen { return .tabletop }
        return .flat
    }

    public static func grid(for posture: Posture, width: Double, height: Double) -> GridSpec {
        let landscape = width > height
        switch posture {
        case .cover:
            // Split view on the inner screen can be very narrow.
            if width < 300 { return GridSpec(columns: 2, rows: 3) }
            return landscape ? GridSpec(columns: 4, rows: 2) : GridSpec(columns: 2, rows: 4)
        case .tabletop:
            return GridSpec(columns: 4, rows: 3)
        case .flat:
            // The jog dial and faders take the rest of the inner screen.
            return landscape ? GridSpec(columns: 5, rows: 4) : GridSpec(columns: 4, rows: 5)
        }
    }
}

public enum Paginator {
    /// Splits a page's keys into screens of at most `capacity` keys.
    public static func screens(of keys: [PadKey], capacity: Int) -> [[PadKey]] {
        guard capacity > 0, !keys.isEmpty else { return keys.isEmpty ? [] : [keys] }
        return stride(from: 0, to: keys.count, by: capacity).map {
            Array(keys[$0..<min($0 + capacity, keys.count)])
        }
    }
}
