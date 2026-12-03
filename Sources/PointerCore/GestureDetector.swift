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

    // Tap: the spike must reach this, rise from below `riseRatio` of it, and fall below `fallRatio`.
    static let tapMinimum = 0.9       // g
    static let riseRatio = 0.45
    static let fallRatio = 0.75
    /// Rotation above this counts as "turning fast"; a tap may have one such sample.
    static let tapRotationLimit = 12.0  // rad/s
    /// The second tap must come this soon after the first.
    static let doubleTapWindow = 0.08...0.6
    // Flick: at least `flickSamples` of the last 5 samples faster than `flickRotation`.
    static let flickRotation = 15.0   // rad/s
    static let flickSamples = 3

    private struct Sample { var time: Double; var acceleration: Double; var rotation: Double }
    private var recent: [Sample] = []
    private var firstTap: Double?
    private var lastSpike = -Double.infinity
    /// No taps until then (after a gesture, the hand is still settling).
    private var tapsBlockedUntil = -Double.infinity
    private var flickBlockedUntil = -Double.infinity

    public init() {}

    /// - Parameters:
    ///   - acceleration: size of the user acceleration (gravity removed), in g.
    ///   - rotation: rotation speed, rad/s.
    ///   - time: seconds, monotonic.
    /// - Returns: a gesture, at most one per sample. Taps are reported one sample late,
    ///   since a spike is only known to be sharp once the next sample is lower.
    public mutating func feed(acceleration: Double, rotation: Double, time: Double) -> Gesture? {
        recent.append(Sample(time: time, acceleration: acceleration, rotation: rotation))
        if recent.count > 8 { recent.removeFirst(recent.count - 8) }
        guard recent.count >= 5 else { return nil }
        let window = recent.suffix(5)

        if time >= flickBlockedUntil,
           window.filter({ $0.rotation > Self.flickRotation }).count >= Self.flickSamples {
            flickBlockedUntil = time + 0.8
            tapsBlockedUntil = time + 0.6
            firstTap = nil
            return .flick
        }

        let n = recent.count
        let before = recent[n - 3], spike = recent[n - 2], after = recent[n - 1]
        let turningFast = window.filter { $0.rotation > Self.tapRotationLimit }.count
        guard spike.acceleration >= Self.tapMinimum,
              before.acceleration < Self.riseRatio * spike.acceleration,
              after.acceleration < Self.fallRatio * spike.acceleration,
              turningFast <= 1,
              spike.time >= tapsBlockedUntil,
              spike.time - lastSpike >= 0.08
        else { return nil }
        lastSpike = spike.time

        if let firstTap, Self.doubleTapWindow.contains(spike.time - firstTap) {
            self.firstTap = nil
            tapsBlockedUntil = spike.time + 0.5
            return .doubleTap
        }
        firstTap = spike.time
        return .tap
    }
}
