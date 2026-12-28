import Foundation

/// How much the dot is smoothed, in five steps. More smoothing = steadier dot, slightly more lag.
///
/// Measured on real recordings of one hand (shake while aiming slowly / lag while aiming slowly):
/// 1: 8.0 pt / 10 ms, 2: 6.9 / 20, 3: 6.4 / 30, 4: 6.0 / 30, 5: 5.7 / 50. No smoothing: 8.9 / 0.
public enum Smoothing: Int, CaseIterable, Sendable {
    case lightest = 1, light, medium, strong, strongest

    public var title: String {
        switch self {
        case .lightest: "1 · Quickest"
        case .light: "2"
        case .medium: "3"
        case .strong: "4"
        case .strongest: "5 · Steadiest"
        }
    }

    /// The next step, starting over after the last.
    public var next: Smoothing { Smoothing(rawValue: rawValue + 1) ?? .lightest }

    /// The width of the screen the steps were measured on, in points.
    public static let referenceWidth = 3440.0

    /// - Parameter screenWidth: the same arm movement covers fewer points on a smaller screen, so
    ///   the speeds are scaled to it. The steps then feel the same on every screen.
    public func makeFilter(screenWidth: Double = referenceWidth) -> OneEuroFilter {
        // Speeds below the floor (points per second) count as still. Sensor noise would
        // otherwise keep opening the bandwidth and let the noise through.
        let (minCutoff, beta, noiseFloor) = switch self {
        case .lightest: (1.2, 0.02, 150.0)
        case .light: (1.2, 0.005, 400.0)
        case .medium: (0.8, 0.004, 600.0)
        case .strong: (0.6, 0.002, 600.0)
        case .strongest: (0.4, 0.001, 800.0)
        }
        let scale = screenWidth > 0 ? screenWidth / Self.referenceWidth : 1
        return OneEuroFilter(minCutoff: minCutoff, beta: beta / scale, derivativeCutoff: 1.0,
                             noiseFloor: noiseFloor * scale)
    }
}

/// One Euro filter (Casiez et al., 2012): strong smoothing when the signal is slow,
/// little lag when it moves fast. Values are in screen points, timestamps in seconds.
public struct OneEuroFilter: Sendable {
    public var minCutoff: Double
    public var beta: Double
    public var derivativeCutoff: Double
    /// Estimated speeds below this (in values per second) count as still: the noise gate.
    public var noiseFloor: Double

    private var lastValue: Double?
    private var lastDerivative: Double = 0
    private var lastTime: Double?

    public init(minCutoff: Double, beta: Double, derivativeCutoff: Double, noiseFloor: Double = 0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.derivativeCutoff = derivativeCutoff
        self.noiseFloor = noiseFloor
    }

    public mutating func reset() {
        lastValue = nil
        lastDerivative = 0
        lastTime = nil
    }

    public mutating func filter(_ value: Double, time: Double) -> Double {
        guard let previous = lastValue, let previousTime = lastTime else {
            lastValue = value
            lastTime = time
            return value
        }
        let dt = time - previousTime
        guard dt > 0 else { return previous }

        let derivative = (value - previous) / dt
        let smoothedDerivative = Self.blend(derivative, lastDerivative, alpha: Self.alpha(cutoff: derivativeCutoff, dt: dt))
        // Noise gate: with a real sensor, noise keeps the estimated speed above zero even when
        // still, and the speed opens the bandwidth (the beta term), which lets still more noise
        // through. Speeds below the floor count as still, so the cutoff stays at minCutoff and
        // the dot holds steady. A real movement crosses the floor within a few samples.
        let speed = max(0, abs(smoothedDerivative) - noiseFloor)
        let cutoff = minCutoff + beta * speed
        let smoothed = Self.blend(value, previous, alpha: Self.alpha(cutoff: cutoff, dt: dt))

        lastValue = smoothed
        lastDerivative = smoothedDerivative
        lastTime = time
        return smoothed
    }

    private static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1 / (2 * .pi * cutoff)
        return 1 / (1 + tau / dt)
    }

    private static func blend(_ new: Double, _ old: Double, alpha: Double) -> Double {
        alpha * new + (1 - alpha) * old
    }
}
