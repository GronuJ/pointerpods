import Foundation

/// Pointing with an AirPod in the hand like a mouse in the air: the dot follows how the AirPod
/// turns, not where it points. Slow turns move it a little, for aiming; quick ones move it far.
///
/// So it needs no calibration for the place you stand at, and works the same on every screen. At an
/// edge the dot stops while the hand may go on, and turning back moves it at once, as with a mouse.
/// Only the beam (see `BeamCalibration`) counts, so twisting the AirPod doesn't move the dot.
public struct AirMouse: Sendable {
    /// How far the dot moves per degree, as a share of the screen's width.
    public static let slowGain = 0.0032, fastGain = 0.0145
    /// Turning slower than the first is all aiming, faster than the second all travelling, in °/s.
    public static let slowSpeed = 5.0, fastSpeed = 60.0
    /// After a longer gap in the motion the hand is somewhere else, and the dot stays put (s).
    static let maxGap = 0.25
    /// Which way an AirPod points in a typical grip, until a calibration has found yours.
    public static let typicalBeam = Vec3(0.1, -0.45, 0.89).normalized

    public var beam: Vec3
    /// -1…1 across the screen, to the right and up.
    public private(set) var position = (x: 0.0, y: 0.0)
    private var last: (attitude: Quat, time: Double)?
    private var speed = 0.0

    public init(beam: Vec3 = typicalBeam) { self.beam = beam }

    /// Puts the dot somewhere, by default in the middle. The hand can be anywhere.
    public mutating func place(x: Double = 0, y: Double = 0) {
        position = (min(max(x, -1), 1), min(max(y, -1), 1))
        rest()
    }

    /// The next sample moves nothing: the hand moved, but the dot shouldn't.
    public mutating func rest() {
        last = nil
        speed = 0
    }

    /// - Parameter aspect: the screen's width divided by its height.
    public mutating func move(attitude: Quat, time: Double, aspect: Double) -> (x: Double, y: Double) {
        guard let last, time - last.time < Self.maxGap else {
            rest()
            self.last = (attitude, time)
            return position
        }
        let dt = time - last.time
        guard dt > 0 else { return position }
        self.last = (attitude, time)

        let turn = BeamCalibration.angles(beam: beam, attitude: attitude, reference: last.attitude)
        // Near straight up or down a small turn is a large change of azimuth.
        let level = Vec3(attitude.rotate(beam).x, attitude.rotate(beam).y, 0).length
        let right = -turn.0 * level * 180 / .pi, up = turn.1 * 180 / .pi

        speed += (hypot(right, up) / dt - speed) * (1 - exp(-dt / 0.06))
        let t = min(max((speed - Self.slowSpeed) / (Self.fastSpeed - Self.slowSpeed), 0), 1)
        let gain = Self.slowGain + (Self.fastGain - Self.slowGain) * t * t * (3 - 2 * t)
        position = (min(max(position.x + right * gain * 2, -1), 1),
                    min(max(position.y + up * gain * 2 * aspect, -1), 1))
        return position
    }
}
