import Foundation

/// Recognises double taps and wrist flicks on an AirPod held in the hand, from its motion alone.
///
/// Tuned on labelled recordings of AirPods Pro at 50 Hz (Tests/…/Fixtures/hand-gestures-part*.csv):
/// part 1 has double taps and flicks to each side, part 2 has movements that must not trigger
/// anything (single taps, fast pointing, wrist rolls, dropping the arm, regripping, talking).
///
/// - A **double tap** is two acceleration bumps 0.1–0.6 s apart with the AirPod hardly turning.
///   One of the two is usually a sharp spike of 1–2.5 g; the other is often much softer (0.3–0.6 g)
///   and can build up over a few samples. So only the stronger one has to be a sharp spike, and
///   the motion has to go quiet between the two.
/// - A **flick** is a fast turn around the vertical: three samples in a row turning faster than
///   8 rad/s, of which more than 5.5 rad/s is around the vertical, always the same way. Rolling the
///   wrist turns just as fast, but mostly around the forearm, so it doesn't count.
///   Turning right (clockwise from above) is a right flick.
public struct GestureDetector: Sendable {
    public enum Direction: Equatable, Sendable {
        case left, right
    }

    public enum Gesture: Equatable, Sendable {
        /// Two taps in quick succession.
        case doubleTap
        /// A quick wrist flick to one side.
        case flick(Direction)
    }

    public struct Parameters: Equatable, Codable, Sendable {
        /// Tap: a bump in acceleration must reach this (g)…
        public var bumpMinimum = 0.3
        /// …and the stronger of the two this, as a sharp spike (g):
        public var strongTap = 0.9
        /// up from below this fraction of it, down below this fraction on the next sample.
        public var riseRatio = 0.45
        public var fallRatio = 0.8
        /// Between the two bumps, acceleration drops below this fraction of the softer one.
        public var dipRatio = 0.5
        /// Around a bump the AirPod turns slower than this (rad/s).
        public var tapRotationLimit = 5.0
        /// Time between the two taps (s).
        public var doubleTapMinGap = 0.1
        public var doubleTapMaxGap = 0.6
        /// Flick: this many samples in a row…
        public var flickSamples = 3
        /// …turning faster than this (rad/s)…
        public var flickRotation = 8.0
        /// …of which at least this much around the vertical, the same way each time (rad/s).
        public var flickVertical = 5.5
        /// After a flick, the next one needs the rotation to calm down below this (rad/s)…
        public var flickRearmRotation = 4.0
        /// …for this many samples, and at least this long after the last flick (s).
        public var flickRearmSamples = 8
        public var flickRearmTime = 1.0
        /// No taps this soon after a flick, and no flicks this soon after a double tap (s).
        public var tapBlockAfterFlick = 0.6
        public var flickBlockAfterDoubleTap = 0.5
        /// No new double tap this soon after one (s).
        public var doubleTapRefractory = 0.5

        public init() {}
    }

    public var parameters: Parameters

    private struct Sample { var time: Double; var acceleration: Double; var rotation: Double; var vertical: Double }
    private struct Bump { var time: Double; var acceleration: Double; var sharp: Bool }
    private var recent: [Sample] = []
    private var bumps: [Bump] = []
    private var flickArmed = true
    private var calmSamples = 0
    private var lastFlick = -Double.infinity
    private var lastDoubleTap = -Double.infinity

    public init(parameters: Parameters = Parameters()) {
        self.parameters = parameters
    }

    /// - Parameters:
    ///   - acceleration: user acceleration (gravity removed), in g, in the device frame.
    ///   - rotationRate: rad/s, in the device frame.
    ///   - gravity: gravity in the device frame (any length).
    ///   - time: seconds, monotonic.
    public mutating func feed(acceleration: Vec3, rotationRate: Vec3, gravity: Vec3, time: Double) -> Gesture? {
        let up = -gravity.normalized
        return feed(acceleration: acceleration.length, rotation: rotationRate.length,
                    vertical: rotationRate.dot(up), time: time)
    }

    /// - Parameters:
    ///   - acceleration: size of the user acceleration, in g.
    ///   - rotation: rotation speed, rad/s.
    ///   - vertical: rotation speed around the upward vertical, rad/s (positive = turning left).
    ///   - time: seconds, monotonic.
    /// - Returns: a gesture, at most one per sample. Double taps are reported one sample late,
    ///   since a bump is only known to be a peak once the next sample is lower.
    public mutating func feed(acceleration: Double, rotation: Double, vertical: Double, time: Double) -> Gesture? {
        let p = parameters
        recent.append(Sample(time: time, acceleration: acceleration, rotation: rotation, vertical: vertical))
        if recent.count > 50 { recent.removeFirst(recent.count - 50) }

        // Re-arm flicks only once the wrist has calmed down.
        calmSamples = rotation < p.flickRearmRotation ? calmSamples + 1 : 0
        if calmSamples >= p.flickRearmSamples, time - lastFlick >= p.flickRearmTime { flickArmed = true }

        let n = recent.count
        if n >= p.flickSamples, flickArmed, time - lastDoubleTap > p.flickBlockAfterDoubleTap {
            let run = recent.suffix(p.flickSamples)
            let sameWay = run.allSatisfy { $0.vertical > 0 } || run.allSatisfy { $0.vertical < 0 }
            if sameWay, run.allSatisfy({ $0.rotation > p.flickRotation && abs($0.vertical) > p.flickVertical }) {
                flickArmed = false
                lastFlick = time
                bumps = []
                // Turning right is clockwise seen from above: negative around the upward vertical.
                return .flick(vertical < 0 ? .right : .left)
            }
        }

        // Is the sample before this one a bump (a local peak)?
        guard n >= 7 else { return nil }
        let before = recent[n - 3], peak = recent[n - 2], after = recent[n - 1]
        guard peak.acceleration >= p.bumpMinimum,
              peak.acceleration > before.acceleration,
              peak.acceleration >= after.acceleration,
              recent[(n - 7)...].allSatisfy({ $0.rotation < p.tapRotationLimit }),
              peak.time - lastFlick > p.tapBlockAfterFlick,
              peak.time - lastDoubleTap > p.doubleTapRefractory
        else { return nil }
        let bump = Bump(time: peak.time, acceleration: peak.acceleration,
                        sharp: before.acceleration < p.riseRatio * peak.acceleration
                            && after.acceleration < p.fallRatio * peak.acceleration)

        for earlier in bumps.reversed() {
            let gap = bump.time - earlier.time
            if gap < p.doubleTapMinGap { continue }
            if gap > p.doubleTapMaxGap { break }
            let strong = earlier.acceleration >= bump.acceleration ? earlier : bump
            let lowest = recent.filter { $0.time > earlier.time && $0.time < bump.time }
                .map(\.acceleration).min() ?? 0
            if strong.acceleration >= p.strongTap, strong.sharp,
               lowest < p.dipRatio * min(earlier.acceleration, bump.acceleration) {
                lastDoubleTap = bump.time
                bumps = []
                return .doubleTap
            }
        }
        bumps.append(bump)
        bumps.removeAll { bump.time - $0.time > p.doubleTapMaxGap }
        return nil
    }
}
