import Foundation

/// Recognises taps and wrist flicks on an AirPod held in the hand, from its motion alone.
///
/// Tuned on a recording of AirPods Pro at 50 Hz (see Tests/…/Fixtures/hand-gestures.csv):
/// - A **tap** is a lone, sharp acceleration spike: one sample of 1–3.5 g between quiet ones,
///   with at most a one-sample rotation blip. Pointing never looks like that; its peaks
///   (up to about 2 g) build up over several samples.
/// - A **flick** is a fast wrist snap: rotation above 15 rad/s for several samples in a row
///   (taps and pointing stay below that, or reach it for one sample only).
public struct GestureDetector: Sendable {
    public enum Gesture: Equatable, Sendable {
        /// A single tap. Nothing happens yet, but the dot can hold still for a moment.
        case tap
        /// Two taps in quick succession.
        case doubleTap
        /// A quick wrist flick.
        case flick
    }

    public struct Parameters: Equatable, Codable, Sendable {
        /// Tap: the spike must reach this (g)…
        public var tapMinimum = 0.9
        /// …rise from below this fraction of it…
        public var riseRatio = 0.45
        /// …and fall below this fraction of it on the next sample.
        public var fallRatio = 0.75
        /// Rotation above this counts as "turning fast"; a tap may have one such sample (rad/s).
        public var tapRotationLimit = 12.0
        /// The second tap must come this long after the first (s).
        public var doubleTapMinGap = 0.08
        public var doubleTapMaxGap = 0.6
        /// Flick: at least `flickSamples` of the last 5 samples faster than this (rad/s).
        public var flickRotation = 15.0
        public var flickSamples = 3
        /// After a flick, the next one needs the rotation to calm down below this (rad/s)…
        public var flickRearmRotation = 5.0
        /// …for this long (s).
        public var flickRearmTime = 0.15
        /// No flick this soon after a tap spike: a tap can make the AirPod wobble (s).
        public var flickBlockAfterTap = 0.5

        public init() {}
    }

    public var parameters: Parameters

    private struct Sample { var time: Double; var acceleration: Double; var rotation: Double }
    private var recent: [Sample] = []
    private var firstTap: Double?
    private var lastSpike = -Double.infinity
    /// No taps until then (after a gesture, the hand is still settling).
    private var tapsBlockedUntil = -Double.infinity
    private var flicksBlockedUntil = -Double.infinity
    /// A flick fired and the rotation hasn't calmed down since.
    private var flickInProgress = false
    private var calmSince: Double?

    public init(parameters: Parameters = Parameters()) {
        self.parameters = parameters
    }

    /// - Parameters:
    ///   - acceleration: size of the user acceleration (gravity removed), in g.
    ///   - rotation: rotation speed, rad/s.
    ///   - time: seconds, monotonic.
    /// - Returns: a gesture, at most one per sample. Taps are reported one sample late,
    ///   since a spike is only known to be sharp once the next sample is lower.
    public mutating func feed(acceleration: Double, rotation: Double, time: Double) -> Gesture? {
        let p = parameters
        recent.append(Sample(time: time, acceleration: acceleration, rotation: rotation))
        if recent.count > 8 { recent.removeFirst(recent.count - 8) }

        // Re-arm flicks only once the wrist has calmed down, not after a fixed time.
        if rotation < p.flickRearmRotation {
            if calmSince == nil { calmSince = time }
            if let calmSince, time - calmSince >= p.flickRearmTime { flickInProgress = false }
        } else {
            calmSince = nil
        }

        guard recent.count >= 5 else { return nil }
        let window = recent.suffix(5)

        if !flickInProgress, time >= flicksBlockedUntil,
           window.filter({ $0.rotation > p.flickRotation }).count >= p.flickSamples {
            flickInProgress = true
            calmSince = nil
            tapsBlockedUntil = time + 0.6
            firstTap = nil
            return .flick
        }

        let n = recent.count
        let before = recent[n - 3], spike = recent[n - 2], after = recent[n - 1]
        let turningFast = window.filter { $0.rotation > p.tapRotationLimit }.count
        guard spike.acceleration >= p.tapMinimum,
              before.acceleration < p.riseRatio * spike.acceleration,
              after.acceleration < p.fallRatio * spike.acceleration,
              turningFast <= 1,
              spike.time >= tapsBlockedUntil,
              spike.time - lastSpike >= 0.08
        else { return nil }
        lastSpike = spike.time
        flicksBlockedUntil = max(flicksBlockedUntil, spike.time + p.flickBlockAfterTap)

        if let firstTap, (p.doubleTapMinGap...p.doubleTapMaxGap).contains(spike.time - firstTap) {
            self.firstTap = nil
            tapsBlockedUntil = spike.time + 0.5
            return .doubleTap
        }
        firstTap = spike.time
        return .tap
    }
}
