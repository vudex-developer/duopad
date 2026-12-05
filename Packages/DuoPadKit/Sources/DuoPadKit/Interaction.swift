import Foundation

/// How long each movement takes, in seconds. From the interaction spec:
/// press 50–80 ms, release 90–130 ms, toggle 120–180 ms, theme 200–300 ms.
public enum InteractionTiming {
    public static let pressDown = 0.065
    public static let release = 0.11
    public static let toggle = 0.15
    public static let themeTransition = 0.25
    /// A cap that was only tapped still stays down this long, so the
    /// press can be seen.
    public static let minimumPressVisible = 0.06
    public static let longPress = 0.5
    /// A second command from the same key sooner than this is a bounce.
    public static let refireGuard = 0.08
    /// How long Success and Error stay on a key.
    public static let resultFlash = 0.7
    /// A command the desktop has not answered by now has failed.
    public static let pendingTimeout = 2.0
}

/// What the key's function is doing. This is separate from whether the cap
/// is physically down: a muted key is Active whether or not a finger is on it.
public enum KeyFunctionState: String, Codable, CaseIterable, Sendable {
    case idle, active, pending, success, disabled, error

    /// Whether a release may send the key's command.
    public var acceptsCommands: Bool { self != .pending && self != .disabled }

    /// Active or Idle for a key, from what the desktop reports. A value the
    /// desktop does not report is nil, and the key then stays Idle.
    public static func derive(actionID: String?, playing: Bool? = nil, muted: Bool? = nil,
                              recording: Bool? = nil, cameraEnabled: Bool? = nil,
                              focusMode: Bool? = nil, timerRunning: Bool? = nil) -> KeyFunctionState {
        let on: Bool?
        switch actionID {
        case "system.mute": on = muted
        case "media.playPause": on = playing
        case "obs.record": on = recording
        case "camera.toggle": on = cameraEnabled
        case "focus.toggle": on = focusMode
        case "timer.toggle": on = timerRunning
        default: on = nil
        }
        return on == true ? .active : .idle
    }
}

/// One key's touch, from finger down to finger up.
///
/// The cap goes down with the finger, and the command runs on release, only
/// if the finger is still on the key. Sliding off lets the cap up and
/// cancels; sliding back on presses it again. A hold fires `longPress` once
/// and the release after it does nothing more. Time is passed in so the
/// rules can be tested.
public struct KeyTouchMachine: Equatable, Sendable {
    public enum Effect: Equatable, Sendable {
        /// The cap moves down.
        case pressDown
        /// The cap comes back up.
        case pressUp
        /// Run the key's command.
        case fire
        case longPress
        /// The touch ended without a command.
        case cancelled
    }

    public var longPressAfter: Double
    public var refireGuard: Double

    public private(set) var isTouching = false
    public private(set) var isInside = false
    public private(set) var longPressFired = false
    private var downAt = 0.0
    private var lastFireAt = -Double.infinity

    public init(longPressAfter: Double = InteractionTiming.longPress,
                refireGuard: Double = InteractionTiming.refireGuard) {
        self.longPressAfter = longPressAfter
        self.refireGuard = refireGuard
    }

    /// Whether the cap is drawn pressed.
    public var isCapDown: Bool { isTouching && isInside }

    /// A second finger on a key that is already held is ignored.
    public mutating func down(at now: Double, enabled: Bool = true) -> [Effect] {
        guard enabled, !isTouching else { return [] }
        isTouching = true
        isInside = true
        longPressFired = false
        downAt = now
        return [.pressDown]
    }

    public mutating func move(inside: Bool) -> [Effect] {
        guard isTouching, inside != isInside else { return [] }
        isInside = inside
        return [inside ? .pressDown : .pressUp]
    }

    /// Call when the hold timer runs out, or at any later time.
    public mutating func poll(at now: Double) -> [Effect] {
        guard isCapDown, !longPressFired, now - downAt >= longPressAfter else { return [] }
        longPressFired = true
        return [.longPress]
    }

    public mutating func up(inside: Bool, at now: Double, canFire: Bool = true) -> [Effect] {
        guard isTouching else { return [] }
        var effects: [Effect] = isCapDown ? [.pressUp] : []
        let held = longPressFired
        isTouching = false
        isInside = false
        longPressFired = false
        if held { return effects }
        if inside, canFire, now - lastFireAt >= refireGuard {
            lastFireAt = now
            effects.append(.fire)
        } else {
            effects.append(.cancelled)
        }
        return effects
    }

    /// The system took the touch away (a call, a system gesture).
    public mutating func cancel() -> [Effect] {
        guard isTouching else { return [] }
        let effects: [Effect] = isCapDown ? [.pressUp, .cancelled] : [.cancelled]
        isTouching = false
        isInside = false
        longPressFired = false
        return effects
    }
}

/// Turning a knob by dragging around its centre.
///
/// The value moves in whole steps (100 for a volume knob, so 1% each), and
/// the same finger travel turns the knob less the further out the finger is,
/// which is how fine adjustment is done. `ticks` is the signed number of steps
/// a drag moved: a jog wheel uses that and ignores the value.
public struct DialTracker: Equatable, Sendable {
    public struct Change: Equatable, Sendable {
        public var value: Double
        public var ticks: Int
    }

    /// Degrees of rotation from 0 to 1.
    public var sweep: Double
    public var steps: Int
    /// A jog wheel has no end stops.
    public var isEndless: Bool
    /// Touches closer to the centre than this part of the radius do not
    /// turn the knob: the angle jumps about there.
    public var deadZone: Double

    private var lastAngle: Double?
    /// The position before rounding to a step.
    private var raw = 0.0
    private var step = 0

    public init(sweep: Double = 270, steps: Int = 100, isEndless: Bool = false, deadZone: Double = 0.18) {
        self.sweep = sweep
        self.steps = max(1, steps)
        self.isEndless = isEndless
        self.deadZone = deadZone
    }

    public var isTurning: Bool { lastAngle != nil }

    public mutating func begin(value: Double) {
        raw = value
        step = Int((value * Double(steps)).rounded())
        lastAngle = nil
    }

    /// `dx`, `dy` is the finger relative to the knob centre, y downward.
    /// Returns nil when the knob did not reach a new step.
    public mutating func drag(dx: Double, dy: Double, radius: Double) -> Change? {
        guard (dx * dx + dy * dy).squareRoot() >= radius * deadZone else {
            lastAngle = nil
            return nil
        }
        let angle = atan2(dy, dx) * 180 / .pi
        defer { lastAngle = angle }
        guard let previous = lastAngle else { return nil }
        raw += Self.shortest(from: previous, to: angle) / sweep
        if !isEndless { raw = min(1, max(0, raw)) }
        let next = Int((raw * Double(steps)).rounded())
        guard next != step else { return nil }
        let ticks = next - step
        step = next
        return Change(value: Double(next) / Double(steps), ticks: ticks)
    }

    public mutating func end() { lastAngle = nil }

    /// The signed turn between two angles, never the long way round.
    public static func shortest(from a: Double, to b: Double) -> Double {
        var delta = (b - a).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta
    }
}

/// Dragging a fader handle along its track.
///
/// A touch on the handle keeps the handle under the finger where it was
/// grabbed. A touch on the bare track moves the handle there.
public struct SliderTracker: Equatable, Sendable {
    private var grabOffset = 0.0
    public private(set) var isDragging = false

    public init() {}

    public mutating func begin(touch: Double, handle: Double, handleHalfWidth: Double) {
        isDragging = true
        let offset = touch - handle
        grabOffset = abs(offset) <= handleHalfWidth ? offset : 0
    }

    /// The value for a touch at `touch`, on a track whose handle centre
    /// runs from `start` to `end`.
    public func value(touch: Double, start: Double, end: Double) -> Double {
        guard end != start else { return 0 }
        return min(1, max(0, (touch - grabOffset - start) / (end - start)))
    }

    public mutating func end() {
        isDragging = false
        grabOffset = 0
    }
}
