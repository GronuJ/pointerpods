import CoreGraphics
import Foundation

/// How far you turn your head to reach the edge of the screen (until you calibrate).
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
    public var invertHorizontal: Bool
    public var invertVertical: Bool

    public init(invertHorizontal: Bool = false, invertVertical: Bool = false) {
        self.invertHorizontal = invertHorizontal
        self.invertVertical = invertVertical
    }
}

/// Turns a head rotation into a point on the screen, like aiming a laser pointer.
public enum PointerMapper {
    /// - Parameters:
    ///   - rotation: head rotation since recentring (see `Quat.relative(to:)`).
    ///   - axes: calibrated or default axes.
    ///   - frame: the area to point in, in AppKit coordinates (origin bottom-left, y up).
    /// - Returns: the point, clamped to `frame`. The recentred pose maps to the centre.
    public static func point(rotation: Vec3, axes: PointerAxes, in frame: CGRect,
                             settings: MappingSettings = MappingSettings()) -> CGPoint {
        let p = axes.position(of: rotation)
        return point(x: p.x, y: p.y, in: frame, settings: settings)
    }

    /// - Parameters: x, y: -1…1 from the left/bottom to the right/top edge.
    public static func point(x: Double, y: Double, in frame: CGRect,
                             settings: MappingSettings = MappingSettings()) -> CGPoint {
        var nx = x, ny = y
        if settings.invertHorizontal { nx = -nx }
        if settings.invertVertical { ny = -ny }
        nx = min(max(nx, -1), 1)
        ny = min(max(ny, -1), 1)
        return CGPoint(x: frame.midX + nx * frame.width / 2,
                       y: frame.midY + ny * frame.height / 2)
    }
}
