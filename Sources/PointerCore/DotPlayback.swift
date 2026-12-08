import Foundation

/// Draws the dot at the display's frame rate (60–120 Hz) from motion samples that arrive in bursts.
///
/// The AirPods measure at a steady 50 Hz, but Bluetooth delivers the samples unevenly: often two
/// or three at once, then nothing for 40–60 ms. Moving the dot whenever a sample arrives makes it
/// stop and jump. Instead, samples are kept with their sensor time, and each frame shows where the
/// dot was a little while ago, interpolated smoothly between samples (Catmull-Rom). That "little
/// while" follows how late samples arrive: it grows at once when they come later and shrinks
/// when they're on time again. It is capped low, so the dot stays responsive; when a gap is longer
/// than that, the dot carries on along its last direction for a few frames instead of stopping.
public struct DotPlayback: Sendable {
    public struct Point: Equatable, Sendable {
        public var x, y: Double
        public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    }

    /// How far behind the frame time the dot is drawn, on top of `clockOffset`, in seconds: how
    /// old the newest sample recently got before the next one arrived, plus `margin`.
    public private(set) var delay: Double
    /// Slack on top of the lateness, in seconds.
    public var margin: Double
    /// The delay never goes beyond this, so the dot can't lag far behind the hand (s).
    public var maxDelay: Double
    /// Past the newest sample, the dot carries on along its last direction for up to this long,
    /// then stops (s). Bridges gaps longer than the delay without a visible stop.
    public var maxExtrapolation: Double
    /// How fast the delay shrinks back when samples arrive on time again (time constant, s).
    public var relax: Double

    private var samples: [(time: Double, point: Point)] = []
    private var lastArrival: Double?
    /// The smallest `arrival - time` seen: the fixed part of the latency, plus any offset between
    /// the sensor's clock and the frame clock. Only the lateness on top of it is jitter.
    public private(set) var clockOffset: Double?

    public init(margin: Double = 0.008, maxDelay: Double = 0.05, maxExtrapolation: Double = 0.03,
                relax: Double = 1.5) {
        self.margin = margin
        self.maxDelay = maxDelay
        self.maxExtrapolation = maxExtrapolation
        self.relax = relax
        self.delay = 0.03
    }

    public mutating func reset() {
        samples.removeAll()
        lastArrival = nil
        clockOffset = nil
    }

    /// Adds a sample.
    /// - Parameters:
    ///   - point: the (already filtered) dot position.
    ///   - time: when the sensor measured it.
    ///   - arrival: when it arrived, on the same clock.
    public mutating func push(_ point: Point, time: Double, arrival: Double) {
        if let last = samples.last, time <= last.time { return }
        // How old the newest sample had become by the time this one arrived: the frames in
        // between had nothing newer to show, so the delay must cover that much.
        clockOffset = min(clockOffset ?? .infinity, arrival - time)
        let lateness = arrival - (samples.last?.time ?? time) - clockOffset!
        if lateness + margin > delay {
            delay = lateness + margin
        } else if let lastArrival {
            let dt = max(0, arrival - lastArrival)
            delay += (lateness + margin - delay) * (1 - exp(-dt / relax))
        }
        delay = min(max(delay, 0), maxDelay)
        lastArrival = arrival
        samples.append((time, point))
        if let newest = samples.last?.time { samples.removeAll { newest - $0.time > 0.5 } }
    }

    /// The sensor time shown at `now`.
    private func renderTime(at now: Double) -> Double { now - (clockOffset ?? 0) - delay }

    /// True if a frame at `now` has run so far past the newest sample that the dot stands still.
    public func isHolding(at now: Double) -> Bool {
        guard let last = samples.last else { return false }
        return renderTime(at: now) > last.time + maxExtrapolation
    }

    /// Where to draw the dot for a frame at `now` (same clock as `arrival`), or nil if there are
    /// no samples yet.
    public func position(at now: Double) -> Point? {
        guard let first = samples.first, let last = samples.last else { return nil }
        let t = renderTime(at: now)
        if t <= first.time { return first.point }
        if t >= last.time {
            // Carry on along the last direction for a moment, then stop.
            guard samples.count >= 2 else { return last.point }
            let previous = samples[samples.count - 2]
            let ahead = min(t - last.time, maxExtrapolation) / (last.time - previous.time)
            return Point(last.point.x + (last.point.x - previous.point.x) * ahead,
                         last.point.y + (last.point.y - previous.point.y) * ahead)
        }
        // The last sample at or before t.
        var i = samples.count - 2
        while i > 0, samples[i].time > t { i -= 1 }
        let p1 = samples[i], p2 = samples[i + 1]
        // At the ends, continue the line through the last two samples.
        let p0 = i > 0 ? samples[i - 1].point : Point(2 * p1.point.x - p2.point.x, 2 * p1.point.y - p2.point.y)
        let p3 = i + 2 < samples.count ? samples[i + 2].point
            : Point(2 * p2.point.x - p1.point.x, 2 * p2.point.y - p1.point.y)
        let u = (t - p1.time) / (p2.time - p1.time)
        return Point(Self.catmullRom(p0.x, p1.point.x, p2.point.x, p3.x, u),
                     Self.catmullRom(p0.y, p1.point.y, p2.point.y, p3.y, u))
    }

    private static func catmullRom(_ p0: Double, _ p1: Double, _ p2: Double, _ p3: Double, _ u: Double) -> Double {
        let u2 = u * u, u3 = u2 * u
        return 0.5 * (2 * p1 + (p2 - p0) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u2 + (3 * p1 - p0 - 3 * p2 + p3) * u3)
    }
}
