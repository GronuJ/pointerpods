import Foundation

/// The guided calibration: look at the centre, then at targets near the right, left, top and
/// bottom edges. Each target is taken once the head has been still there for a moment.
public struct CalibrationSession: Sendable {
    public enum Step: Int, CaseIterable, Sendable {
        case center, right, left, top, bottom

        /// Where the target sits, -1…1 like `PointerAxes.position(of:)`.
        public var target: (x: Double, y: Double) {
            let f = CalibrationSession.targetFraction
            switch self {
            case .center: return (0, 0)
            case .right: return (f, 0)
            case .left: return (-f, 0)
            case .top: return (0, f)
            case .bottom: return (0, -f)
            }
        }

        public var instruction: String {
            switch self {
            case .center: "Look at the ring in the middle and hold still"
            case .right: "Now look at the ring on the right and hold still"
            case .left: "Now the ring on the left"
            case .top: "Now the ring at the top"
            case .bottom: "And the ring at the bottom"
            }
        }
    }

    public enum Event: Equatable, Sendable {
        /// Nothing new yet.
        case none
        /// Moved on to `step`. If `recenter` is set, the current pose becomes the centre.
        case advanced(to: Step, recenter: Bool)
        case finished(PointerAxes)
        case failed(String)
    }

    /// Targets sit a bit inside the edges so they are fully visible.
    public static let targetFraction = 0.85
    /// Head speed below which it counts as still, in rad/s (about 9°/s).
    public static let stillSpeed = 0.15
    /// How long to hold still on a target, in seconds.
    public static let holdTime = 0.8
    /// Minimum time on each step, so a target isn't taken before you've looked at it.
    public static let minStepTime = 1.0
    /// An edge target needs the head turned at least this far from the centre (3°).
    public static let minEdgeAngle = 3.0 * .pi / 180
    /// While holding still, the head must stay within this angle of the average (1.5°).
    public static let maxSpread = 1.5 * .pi / 180

    public private(set) var step: Step = .center
    private var stepStart: Double?
    private var stillSince: Double?
    private var window: [(time: Double, rotation: Vec3)] = []
    private var captured: [Step: Vec3] = [:]

    public init() {}

    /// - Parameters:
    ///   - rotation: head rotation relative to the current centre.
    ///   - speed: head rotation speed in rad/s.
    ///   - time: seconds, monotonic.
    public mutating func feed(rotation: Vec3, speed: Double, time: Double) -> Event {
        if stepStart == nil { stepStart = time }
        guard speed < Self.stillSpeed else {
            stillSince = nil
            window.removeAll()
            return .none
        }
        if stillSince == nil { stillSince = time }
        window.append((time, rotation))
        window.removeAll { time - $0.time > Self.holdTime }

        guard let stepStart, let stillSince,
              time - stepStart >= Self.minStepTime, time - stillSince >= Self.holdTime
        else { return .none }
        let mean = window.reduce(Vec3.zero) { $0 + $1.rotation } / Double(window.count)
        // A slow drift can stay under the speed limit; only take a pose that is really held.
        guard window.allSatisfy({ ($0.rotation - mean).length < Self.maxSpread }) else { return .none }
        if step != .center && mean.length < Self.minEdgeAngle { return .none }

        captured[step] = step == .center ? .zero : mean
        self.stepStart = nil
        self.stillSince = nil
        window.removeAll()

        guard let next = Step(rawValue: step.rawValue + 1) else { return finish() }
        let wasCenter = step == .center
        step = next
        return .advanced(to: next, recenter: wasCenter)
    }

    private func finish() -> Event {
        guard let right = captured[.right], let left = captured[.left],
              let top = captured[.top], let bottom = captured[.bottom],
              let axes = PointerAxes.calibrated(right: right, left: left, top: top, bottom: bottom,
                                                targetFraction: Self.targetFraction)
        else {
            return .failed("Calibration didn't work: turn your head a bit more toward each ring")
        }
        return .finished(axes)
    }
}
