import Foundation

public struct Vec3: Equatable, Codable, Sendable {
    public var x, y, z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = Vec3(0, 0, 0)

    public static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func * (a: Vec3, s: Double) -> Vec3 { Vec3(a.x * s, a.y * s, a.z * s) }
    public static func / (a: Vec3, s: Double) -> Vec3 { Vec3(a.x / s, a.y / s, a.z / s) }
    public static prefix func - (a: Vec3) -> Vec3 { Vec3(-a.x, -a.y, -a.z) }

    public func dot(_ b: Vec3) -> Double { x * b.x + y * b.y + z * b.z }
    public func cross(_ b: Vec3) -> Vec3 { Vec3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x) }
    public var length: Double { dot(self).squareRoot() }
    public var normalized: Vec3 { length > 0 ? self / length : self }
}

/// A unit quaternion. CoreMotion attitudes rotate the device frame into the world frame:
/// gravity seen by the device is `q⁻¹ · down · q` (checked on AirPods Pro).
public struct Quat: Equatable, Sendable {
    public var x, y, z, w: Double

    public init(x: Double, y: Double, z: Double, w: Double) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }

    public static let identity = Quat(x: 0, y: 0, z: 0, w: 1)

    public init(axis: Vec3, angle: Double) {
        let a = axis.normalized * sin(angle / 2)
        self.init(x: a.x, y: a.y, z: a.z, w: cos(angle / 2))
    }

    /// The rotation given as axis × angle (the inverse of `rotationVector`).
    public init(rotationVector r: Vec3) {
        let angle = r.length
        self = angle < 1e-12 ? .identity : Quat(axis: r, angle: angle)
    }

    /// The mean of nearby attitudes (signs aligned, then normalised).
    public static func average(_ qs: [Quat]) -> Quat {
        guard let first = qs.first else { return .identity }
        var sx = 0.0, sy = 0.0, sz = 0.0, sw = 0.0
        for q in qs {
            let s: Double = q.x * first.x + q.y * first.y + q.z * first.z + q.w * first.w < 0 ? -1 : 1
            sx += s * q.x; sy += s * q.y; sz += s * q.z; sw += s * q.w
        }
        let n = (sx * sx + sy * sy + sz * sz + sw * sw).squareRoot()
        return n > 0 ? Quat(x: sx / n, y: sy / n, z: sz / n, w: sw / n) : first
    }

    public var vector: Vec3 { Vec3(x, y, z) }
    public var conjugate: Quat { Quat(x: -x, y: -y, z: -z, w: w) }

    public static func * (a: Quat, b: Quat) -> Quat {
        let v = b.vector * a.w + a.vector * b.w + a.vector.cross(b.vector)
        return Quat(x: v.x, y: v.y, z: v.z, w: a.w * b.w - a.vector.dot(b.vector))
    }

    /// Rotates `v` by this quaternion: q · v · q⁻¹.
    public func rotate(_ v: Vec3) -> Vec3 {
        let t = vector.cross(v) * 2
        return v + t * w + vector.cross(t)
    }

    /// The rotation as one vector: axis × angle in radians, taking the shorter way round.
    public var rotationVector: Vec3 {
        var q = self
        if q.w < 0 { q = Quat(x: -q.x, y: -q.y, z: -q.z, w: -q.w) }
        let s = q.vector.length
        if s < 1e-9 { return q.vector * 2 }
        return q.vector / s * (2 * atan2(s, q.w))
    }

    /// The rotation from `reference` to `self`, expressed in the reference's own device frame.
    /// The AirPods sit still in the ears, so this frame turns with the head. A head turn gives
    /// the same vector whichever way you face when you recenter.
    public func relative(to reference: Quat) -> Vec3 {
        (reference.conjugate * self).rotationVector
    }
}
