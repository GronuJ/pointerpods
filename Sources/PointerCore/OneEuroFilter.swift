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
        case .light: 3.0
        case .medium: 1.5
        case .strong: 0.6
        }
    }

    public func makeFilter() -> OneEuroFilter {
        OneEuroFilter(minCutoff: minCutoff, beta: 0.02, derivativeCutoff: 1.0)
    }
}

/// One Euro filter (Casiez et al., 2012): strong smoothing when the signal is slow,
/// little lag when it moves fast. Values are in screen points, timestamps in seconds.
public struct OneEuroFilter: Sendable {
    public var minCutoff: Double
    public var beta: Double
    public var derivativeCutoff: Double

    private var lastValue: Double?
    private var lastDerivative: Double = 0
    private var lastTime: Double?

    public init(minCutoff: Double, beta: Double, derivativeCutoff: Double) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.derivativeCutoff = derivativeCutoff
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
        let cutoff = minCutoff + beta * abs(smoothedDerivative)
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
