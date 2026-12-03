import Foundation

/// How head rotation maps to the screen. `right` is the head rotation (a rotation vector in the
/// AirPods' frame, see `Quat.relative(to:)`) that moves the dot from the centre to the right
/// edge. `up` is the rotation that moves it to the top edge. Any rotation is split into these
/// two directions, so the AirPods can sit at any angle in the ears.
public struct PointerAxes: Equatable, Codable, Sendable {
    public var right: Vec3
    public var up: Vec3

    public init(right: Vec3, up: Vec3) {
        self.right = right
        self.up = up
    }

    /// Used until you calibrate. Left/right is a turn around the vertical, measured from gravity,
    /// so it is right however the buds sit. Up/down is a tilt around the horizontal part of the
    /// buds' x axis, which is only roughly sideways. Calibration fixes that.
    /// - Parameter gravity: gravity in the AirPods' frame at the recentred pose.
    public static func defaults(gravity: Vec3, sensitivity: Sensitivity) -> PointerAxes {
        let vertical = gravity.length > 0.1 ? (-gravity).normalized : Vec3(0, 0, 1)
        var sideways = Vec3(1, 0, 0) - vertical * vertical.x
        if sideways.length < 0.3 { sideways = Vec3(0, 1, 0) - vertical * vertical.y }
        sideways = sideways.normalized

        let h = sensitivity.horizontalRangeDegrees * .pi / 180
        let v = sensitivity.verticalRangeDegrees * .pi / 180
        // Turning right is a clockwise (negative) turn around the upward vertical.
        return PointerAxes(right: vertical * -h, up: sideways * v)
    }

    /// Builds the axes from where you looked at the four edge targets, relative to the centre.
    /// Returns nil if the head hardly moved, or left/right and up/down were nearly the same motion.
    /// - Parameter targetFraction: how far out the targets sit (1 = the very edge).
    public static func calibrated(right: Vec3, left: Vec3, top: Vec3, bottom: Vec3,
                                  targetFraction: Double) -> PointerAxes? {
        let r = (right - left) / (2 * targetFraction)
        let u = (top - bottom) / (2 * targetFraction)
        let minimum = 2.0 * .pi / 180
        guard r.length > minimum, u.length > minimum else { return nil }
        let cosine = abs(r.dot(u)) / (r.length * u.length)
        guard cosine < 0.85 else { return nil }  // need at least ~30° between the two motions
        return PointerAxes(right: r, up: u)
    }

    /// Where `rotation` points, as (x, y) with -1…1 spanning the screen (not clamped).
    /// Solves rotation ≈ x·right + y·up in the least-squares sense; the leftover (mostly
    /// rolling the head) is ignored.
    public func position(of rotation: Vec3) -> (x: Double, y: Double) {
        let a11 = right.dot(right), a12 = right.dot(up), a22 = up.dot(up)
        let b1 = right.dot(rotation), b2 = up.dot(rotation)
        let det = a11 * a22 - a12 * a12
        guard abs(det) > 1e-12 else { return (0, 0) }
        return ((a22 * b1 - a12 * b2) / det, (a11 * b2 - a12 * b1) / det)
    }
}
