import Foundation

/// The guided calibration. On the head: look at the middle, then at targets near the right,
/// left, top and bottom edges. In the hand: point at the middle, then at the four corners.
/// Each target is taken once the AirPod has been still there for a moment.
public struct CalibrationSession: Sendable {
    public enum Step: Sendable, Hashable {
        case center, right, left, top, bottom
        case topLeft, topRight, bottomRight, bottomLeft

        /// Where the target sits, -1…1 like `PointerAxes.position(of:)`.
        public var target: (x: Double, y: Double) {
            let f = CalibrationSession.targetFraction
            switch self {
            case .center: return (0, 0)
            case .right: return (f, 0)
            case .left: return (-f, 0)
            case .top: return (0, f)
            case .bottom: return (0, -f)
            case .topLeft: return (-f, f)
            case .topRight: return (f, f)
            case .bottomRight: return (f, -f)
            case .bottomLeft: return (-f, -f)
            }
        }

        public var instruction: String { instruction(handHeld: false) }

        /// - Parameter handHeld: an AirPod held in the hand is aimed with the arm.
        public func instruction(handHeld: Bool) -> String {
            switch self {
            case .center:
                return handHeld ? "Point your arm at the middle, like a laser pointer, and hold still"
                                : "Look at the middle and hold still"
            case .right: return "Now look at the ring on the right"
            case .left: return "The ring on the left"
            case .top: return "The ring at the top"
            case .bottom: return "And the ring at the bottom"
            case .topLeft: return "Now the top-left corner"
            case .topRight: return "The top-right corner"
            case .bottomRight: return "The bottom-right corner"
            case .bottomLeft: return "And the bottom-left corner"
            }
        }
    }

    public enum Result: Equatable, Sendable {
        case head(PointerAxes)
        case hand(BeamCalibration)
    }

    public enum Event: Equatable, Sendable {
        /// Nothing new yet.
        case none
        /// Moved on to `step`. If `recenter` is set, the current pose becomes the centre.
        case advanced(to: Step, recenter: Bool)
        case finished(Result)
        case failed(String)
    }

    /// Targets sit a bit inside the edges so they are fully visible.
    public static let targetFraction = 0.85
    /// Speed below which the AirPod counts as still, in rad/s (about 9°/s).
    public static let stillSpeed = 0.15
    /// How long to hold still on a target, in seconds.
    public static let holdTime = 0.8
    /// Minimum time on each step, so a target isn't taken before you've looked at it.
    public static let minStepTime = 1.0
    /// A target away from the middle needs the AirPod turned at least this far (3°).
    public static let minEdgeAngle = 3.0 * .pi / 180
    /// While holding still, the AirPod must stay within this angle of the average (1.5°).
    public static let maxSpread = 1.5 * .pi / 180

    public let handHeld: Bool
    public let steps: [Step]
    private var index = 0
    private var stepStart: Double?
    private var stillSince: Double?
    private var window: [(time: Double, rotation: Vec3, attitude: Quat)] = []
    private var captured: [Step: (rotation: Vec3, attitude: Quat)] = [:]

    public var step: Step { steps[index] }
    /// 1-based, for "2/5".
    public var stepNumber: Int { index + 1 }

    /// How far the current step is towards being captured, 0…1: it fills while you hold still
    /// and drops back to 0 when you move. For drawing a progress ring around the target.
    public private(set) var holdProgress = 0.0

    public init(handHeld: Bool = false) {
        self.handHeld = handHeld
        steps = handHeld ? [.center, .topLeft, .topRight, .bottomRight, .bottomLeft]
                         : [.center, .right, .left, .top, .bottom]
    }

    /// - Parameters:
    ///   - rotation: rotation relative to the current centre (see `Quat.relative(to:)`).
    ///   - attitude: the CoreMotion attitude (needed in the hand).
    ///   - speed: rotation speed in rad/s.
    ///   - time: seconds, monotonic.
    public mutating func feed(rotation: Vec3, attitude: Quat = .identity, speed: Double, time: Double) -> Event {
        if stepStart == nil { stepStart = time }
        guard speed < Self.stillSpeed else {
            stillSince = nil
            window.removeAll()
            holdProgress = 0
            return .none
        }
        if stillSince == nil { stillSince = time }
        if let stepStart, let stillSince {
            // Full only on capture: a held pose that isn't steady enough stops just short.
            holdProgress = min(0.97, (time - stillSince) / Self.holdTime, (time - stepStart) / Self.minStepTime)
        }
        window.append((time, rotation, attitude))
        window.removeAll { time - $0.time > Self.holdTime }

        guard let stepStart, let stillSince,
              time - stepStart >= Self.minStepTime, time - stillSince >= Self.holdTime
        else { return .none }
        let mean = window.reduce(Vec3.zero) { $0 + $1.rotation } / Double(window.count)
        // A slow drift can stay under the speed limit; only take a pose that is really held.
        guard window.allSatisfy({ ($0.rotation - mean).length < Self.maxSpread }) else { return .none }
        if step != .center && mean.length < Self.minEdgeAngle { return .none }

        captured[step] = (step == .center ? .zero : mean, Quat.average(window.map(\.attitude)))
        self.stepStart = nil
        self.stillSince = nil
        window.removeAll()
        holdProgress = 0

        guard index + 1 < steps.count else { return finish() }
        let wasCenter = step == .center
        index += 1
        return .advanced(to: step, recenter: wasCenter)
    }

    private func finish() -> Event {
        if handHeld {
            guard let c = captured[.center]?.attitude, let tl = captured[.topLeft]?.attitude,
                  let tr = captured[.topRight]?.attitude, let br = captured[.bottomRight]?.attitude,
                  let bl = captured[.bottomLeft]?.attitude,
                  let beam = BeamCalibration.calibrated(center: c, topLeft: tl, topRight: tr,
                                                        bottomRight: br, bottomLeft: bl,
                                                        targetFraction: Self.targetFraction)
            else {
                return .failed("Calibration didn't work: point at each corner with your whole arm")
            }
            return .finished(.hand(beam))
        }
        guard let right = captured[.right]?.rotation, let left = captured[.left]?.rotation,
              let top = captured[.top]?.rotation, let bottom = captured[.bottom]?.rotation,
              let axes = PointerAxes.calibrated(right: right, left: left, top: top, bottom: bottom,
                                                targetFraction: Self.targetFraction)
        else {
            return .failed("Calibration didn't work: turn your head a bit more toward each ring")
        }
        return .finished(.head(axes))
    }
}
