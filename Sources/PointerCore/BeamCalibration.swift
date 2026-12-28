import Foundation

/// Pointing with an AirPod held in the hand, modelled like a laser pointer.
///
/// The AirPod has a "beam": the direction in its own frame that points along your arm. The dot
/// follows only where that beam points: how far it swings left/right around the vertical
/// (azimuth) and how far it rises or drops (elevation). Twisting the AirPod around the beam
/// between your fingers changes neither, so it doesn't move the dot. How you hold the AirPod
/// doesn't matter either, since calibration finds the beam for your grip.
///
/// The calibration points at the four corners of the screen. Seen from where you stand, the
/// screen is a trapezoid in (azimuth, elevation), not a rectangle (for example when you stand
/// off to one side). A perspective mapping (homography) sends each corner exactly where you pointed,
/// and four triangles around the middle do the same for the middle.
///
/// AirPods only measure orientation, not position, so moving the hand sideways without turning
/// it doesn't move the dot. But pointing with your arm turns the AirPod by as much as your arm.
public struct BeamCalibration: Equatable, Codable, Sendable {
    /// The pointing direction in the AirPod's own frame.
    public var beam: Vec3
    /// Row-major 3×3 homography from (azimuth, elevation) change in radians to screen -1…1.
    public var homography: [Double]
    /// The (azimuth, elevation) box the corners span, widened. Angles are clamped to it before
    /// mapping, so pointing far off-screen can't flip the perspective mapping.
    public var angleBounds: [Double]  // minA, maxA, minE, maxE

    /// - Parameters: attitude, reference: CoreMotion attitudes (device to world, z up).
    /// - Returns: (x, y) with -1…1 spanning the screen (not clamped), relative to the pose
    ///   at `reference`, which should be pointing at the middle.
    public func position(attitude: Quat, reference: Quat) -> (x: Double, y: Double) {
        var (a, e) = Self.angles(beam: beam, attitude: attitude, reference: reference)
        a = min(max(a, angleBounds[0]), angleBounds[1])
        e = min(max(e, angleBounds[2]), angleBounds[3])
        if let p = betweenTargets(a, e) { return p }
        let h = homography
        let w = h[6] * a + h[7] * e + h[8]
        guard abs(w) > 1e-9 else { return (0, 0) }
        return ((h[0] * a + h[1] * e + h[2]) / w, (h[3] * a + h[4] * e + h[5]) / w)
    }

    /// The corners alone fix the homography, and arms don't swing evenly: pointing at the middle
    /// could land a fifth of the screen away from it. So the middle counts too: it and two
    /// neighbouring corners form a triangle, and the dot moves evenly within each of the four.
    /// Beyond the corners each triangle simply goes on. nil if the middle isn't inside the corners.
    private func betweenTargets(_ a: Double, _ e: Double) -> (x: Double, y: Double)? {
        let f = CalibrationSession.targetFraction
        let targets = [(-f, f), (f, f), (f, -f), (-f, -f)]
        let corners = targets.compactMap { angles(at: $0) }
        guard corners.count == 4 else { return nil }
        var best: (inside: Double, x: Double, y: Double)?
        for i in 0..<4 {
            let p = corners[i], q = corners[(i + 1) % 4], t = targets[i], u = targets[(i + 1) % 4]
            let area = p.0 * q.1 - p.1 * q.0
            // Azimuth grows to the left, so going round clockwise is positive here.
            guard area > 1e-6 else { return nil }
            let m = (a * q.1 - e * q.0) / area, n = (p.0 * e - p.1 * a) / area
            if best == nil || min(m, n) > best!.inside { best = (min(m, n), m * t.0 + n * u.0, m * t.1 + n * u.1) }
        }
        return best.map { ($0.x, $0.y) }
    }

    /// The homography backwards: the (azimuth, elevation) that lands on a point of the screen.
    private func angles(at p: (Double, Double)) -> (Double, Double)? {
        let h = homography
        let a = h[0] - p.0 * h[6], b = h[1] - p.0 * h[7], c = p.0 * h[8] - h[2]
        let d = h[3] - p.1 * h[6], e = h[4] - p.1 * h[7], g = p.1 * h[8] - h[5]
        let det = a * e - b * d
        guard abs(det) > 1e-9 else { return nil }
        return ((c * e - b * g) / det, (a * g - c * d) / det)
    }

    /// Builds the calibration from the AirPod's attitude while pointing at the middle and at
    /// targets near the four corners. Returns nil if the arm hardly moved or the corners
    /// don't form a proper shape.
    /// - Parameter targetFraction: how far out the corner targets sit (1 = the very corner).
    public static func calibrated(center: Quat, topLeft: Quat, topRight: Quat,
                                  bottomRight: Quat, bottomLeft: Quat,
                                  targetFraction f: Double) -> BeamCalibration? {
        // Raising the arm from a bottom corner to the top corner above it turns the AirPod around
        // a horizontal axis across the arm. The beam is horizontal and square to that axis.
        let tilt = (topLeft * bottomLeft.conjugate).rotationVector
            + (topRight * bottomRight.conjugate).rotationVector
        let across = Vec3(tilt.x, tilt.y, 0)
        guard across.length > 2 * minimumSwing else { return nil }
        let beam = center.conjugate.rotate(Vec3(0, 0, 1).cross(across).normalized)

        let corners = [topLeft, topRight, bottomRight, bottomLeft]
            .map { angles(beam: beam, attitude: $0, reference: center) }
        let targets = [(-f, f), (f, f), (f, -f), (-f, -f)]

        // Enough swing both ways, and the corners go round in the expected order (convex).
        let width = min(corners[1].0 - corners[0].0, corners[2].0 - corners[3].0)
        let height = min(corners[0].1 - corners[3].1, corners[1].1 - corners[2].1)
        // Turning right is clockwise from above, so azimuth falls from left to right.
        guard -width > minimumSwing, height > minimumSwing, isConvex(corners) else { return nil }

        guard let h = solveHomography(from: corners, to: targets) else { return nil }
        let azimuths = corners.map(\.0), elevations = corners.map(\.1)
        let padA = (azimuths.max()! - azimuths.min()!) * 0.25
        let padE = (elevations.max()! - elevations.min()!) * 0.25
        return BeamCalibration(beam: beam, homography: h,
                               angleBounds: [azimuths.min()! - padA, azimuths.max()! + padA,
                                             elevations.min()! - padE, elevations.max()! + padE])
    }

    /// The arm must swing at least this far between opposite targets (4°).
    static let minimumSwing = 4.0 * .pi / 180

    /// Azimuth and elevation change of the beam from `reference` to `attitude`, in radians.
    static func angles(beam: Vec3, attitude: Quat, reference: Quat) -> (Double, Double) {
        let now = direction(attitude.rotate(beam))
        let then = direction(reference.rotate(beam))
        return (wrap(now.azimuth - then.azimuth), now.elevation - then.elevation)
    }

    private static func direction(_ v: Vec3) -> (azimuth: Double, elevation: Double) {
        let n = v.normalized
        return (atan2(n.y, n.x), asin(min(max(n.z, -1), 1)))
    }

    private static func wrap(_ a: Double) -> Double {
        var a = a.truncatingRemainder(dividingBy: 2 * .pi)
        if a <= -.pi { a += 2 * .pi }
        if a > .pi { a -= 2 * .pi }
        return a
    }

    private static func isConvex(_ p: [(Double, Double)]) -> Bool {
        var sign = 0.0
        for i in 0..<p.count {
            let a = p[i], b = p[(i + 1) % p.count], c = p[(i + 2) % p.count]
            let cross = (b.0 - a.0) * (c.1 - b.1) - (b.1 - a.1) * (c.0 - b.0)
            if abs(cross) < 1e-12 { return false }
            if sign == 0 { sign = cross } else if (cross > 0) != (sign > 0) { return false }
        }
        return true
    }

    /// The homography sending four points to four points (h33 = 1), or nil if degenerate.
    private static func solveHomography(from src: [(Double, Double)], to dst: [(Double, Double)]) -> [Double]? {
        var m: [[Double]] = []
        for (s, d) in zip(src, dst) {
            let (x, y) = s, (u, v) = d
            m.append([x, y, 1, 0, 0, 0, -u * x, -u * y, u])
            m.append([0, 0, 0, x, y, 1, -v * x, -v * y, v])
        }
        // Gaussian elimination with partial pivoting on the 8×9 augmented matrix.
        for col in 0..<8 {
            guard let pivot = (col..<8).max(by: { abs(m[$0][col]) < abs(m[$1][col]) }),
                  abs(m[pivot][col]) > 1e-12 else { return nil }
            m.swapAt(col, pivot)
            for row in 0..<8 where row != col {
                let factor = m[row][col] / m[col][col]
                if factor != 0 { for k in col..<9 { m[row][k] -= factor * m[col][k] } }
            }
        }
        return (0..<8).map { m[$0][8] / m[$0][$0] } + [1]
    }
}
