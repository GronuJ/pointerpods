import Foundation

/// How much the dot is smoothed. More smoothing = steadier dot, slightly more lag.
public enum Smoothing: String, CaseIterable, Sendable {
    case light, medium, strong

    public var title: String {
        switch self {
        case .light: "Light"
        case .medium: "Medium"
        case .strong: "Strong"
        }
    }

    /// One Euro filter cutoff when the head is still, in Hz. Lower = steadier.
    public var minCutoff: Double {
        switch self {
        case .light: 2.5
        case .medium: 1.2
        case .strong: 0.5
        }
    }

    /// Speeds below this (in screen points per second) count as still. Sensor noise would
    /// otherwise keep opening the bandwidth and let the noise through. 150 pt/s is a slow,
    /// deliberate point, about 7% of the screen width per second.
    public var noiseFloor: Double { 150 }

    public func makeFilter() -> OneEuroFilter {
        OneEuroFilter(minCutoff: minCutoff, beta: 0.02, derivativeCutoff: 1.0, noiseFloor: noiseFloor)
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
