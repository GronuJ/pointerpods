import CoreGraphics
import Foundation

/// How far you turn your head to reach the edge of the screen.
public enum Sensitivity: String, CaseIterable, Sendable {
    case low, medium, high

    public var title: String {
        switch self {
        case .low: "Low (big head movements)"
        case .medium: "Medium"
        case .high: "High (small head movements)"
        }
    }

    /// Head turn (left/right) from the centre to the left or right edge, in degrees.
    public var horizontalRangeDegrees: Double {
        switch self {
        case .low: 30
        case .medium: 20
        case .high: 12
        }
    }

    /// Head tilt (up/down) from the centre to the top or bottom edge, in degrees.
    public var verticalRangeDegrees: Double {
        switch self {
        case .low: 18
        case .medium: 12
        case .high: 8
        }
    }
}

public struct MappingSettings: Equatable, Sendable {
    public var sensitivity: Sensitivity
    public var invertHorizontal: Bool
    public var invertVertical: Bool

    public init(sensitivity: Sensitivity = .medium, invertHorizontal: Bool = false, invertVertical: Bool = false) {
        self.sensitivity = sensitivity
        self.invertHorizontal = invertHorizontal
        self.invertVertical = invertVertical
    }
}

/// Turns a head orientation into a point on the screen, like aiming a laser pointer.
public enum PointerMapper {
    /// - Parameters:
    ///   - yaw: head turn in radians relative to the recentred pose. Positive = turned left
    ///     (CoreMotion's counter-clockwise-from-above convention).
    ///   - pitch: head tilt in radians relative to the recentred pose. Positive = tilted up.
    ///   - frame: the area to point in, in AppKit coordinates (origin bottom-left, y up).
    /// - Returns: the point, clamped to `frame`. The recentred pose maps to the centre.
    public static func point(yaw: Double, pitch: Double, in frame: CGRect, settings: MappingSettings) -> CGPoint {
        let horizontalRange = settings.sensitivity.horizontalRangeDegrees * .pi / 180
        let verticalRange = settings.sensitivity.verticalRangeDegrees * .pi / 180

        // Turning left moves the dot left, so a positive yaw is a negative x.
        var nx = -wrapAngle(yaw) / horizontalRange
        var ny = wrapAngle(pitch) / verticalRange
        if settings.invertHorizontal { nx = -nx }
        if settings.invertVertical { ny = -ny }
        nx = min(max(nx, -1), 1)
        ny = min(max(ny, -1), 1)

        return CGPoint(x: frame.midX + nx * frame.width / 2,
                       y: frame.midY + ny * frame.height / 2)
    }

    /// Wraps an angle into (-π, π], so turning past ±180° does not jump the dot across the screen.
    public static func wrapAngle(_ angle: Double) -> Double {
        var a = angle.truncatingRemainder(dividingBy: 2 * .pi)
        if a <= -.pi { a += 2 * .pi }
        if a > .pi { a -= 2 * .pi }
        return a
    }
}
