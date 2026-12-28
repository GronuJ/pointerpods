import CoreGraphics
import XCTest
@testable import PointerCore

private func degrees(_ d: Double) -> Double { d * .pi / 180 }

private func assertEqual(_ a: Vec3, _ b: Vec3, accuracy: Double = 1e-9, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.x, b.x, accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(a.y, b.y, accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(a.z, b.z, accuracy: accuracy, file: file, line: line)
}

final class QuatTests: XCTestCase {
    func testRotationVectorOfAxisAngle() {
        let q = Quat(axis: Vec3(0, 0, 1), angle: degrees(30))
        assertEqual(q.rotationVector, Vec3(0, 0, degrees(30)))
    }

    func testRotationVectorTakesTheShortWay() {
        let q = Quat(axis: Vec3(1, 0, 0), angle: degrees(350))
        assertEqual(q.rotationVector, Vec3(degrees(-10), 0, 0))
    }

    func testRelativeRotationIsInTheReferenceDeviceFrame() {
        // Buds tilted 30° in the ears, then the head turns 10° around the buds' own z axis:
        // the relative rotation must not depend on the tilt.
        let tilted = Quat(axis: Vec3(1, 0, 0), angle: degrees(30))
        let turned = tilted * Quat(axis: Vec3(0, 0, 1), angle: degrees(10))
        assertEqual(turned.relative(to: tilted), Vec3(0, 0, degrees(10)))
    }

    func testRotateMatchesCoreMotionGravityConvention() {
        // Device pitched 90° nose-up: gravity in the device frame points along -y.
        let q = Quat(axis: Vec3(1, 0, 0), angle: degrees(90))
        assertEqual(q.conjugate.rotate(Vec3(0, 0, -1)), Vec3(0, -1, 0))
    }
}

final class PointerAxesTests: XCTestCase {
    func testDefaultsWithLevelBuds() {
        let axes = PointerAxes.defaults(gravity: Vec3(0, 0, -1), sensitivity: .medium)
        // Turning left (positive around up) moves left; tilting around x moves up.
        let left = axes.position(of: Vec3(0, 0, degrees(10)))
        XCTAssertEqual(left.x, -0.5, accuracy: 1e-9)
        XCTAssertEqual(left.y, 0, accuracy: 1e-9)
        let up = axes.position(of: Vec3(degrees(6), 0, 0))
        XCTAssertEqual(up.x, 0, accuracy: 1e-9)
        XCTAssertEqual(up.y, 0.5, accuracy: 1e-9)
    }

    func testDefaultsUseGravityForLeftRightWhenBudsAreTilted() {
        // Buds pitched 40°: a pure turn around the true vertical must give pure left/right.
        let tilt = Quat(axis: Vec3(1, 0, 0), angle: degrees(40))
        let gravity = tilt.conjugate.rotate(Vec3(0, 0, -1))
        let axes = PointerAxes.defaults(gravity: gravity, sensitivity: .medium)
        let turnedLeft = Quat(axis: Vec3(0, 0, 1), angle: degrees(10)) * tilt
        let p = axes.position(of: turnedLeft.relative(to: tilt))
        XCTAssertEqual(p.x, -0.5, accuracy: 1e-6)
        XCTAssertEqual(p.y, 0, accuracy: 1e-6)
    }

    func testCalibrationUndoesARotatedMounting() {
        // The buds' axes are turned 45° against the head: the user's "rotated 45 degrees".
        let c = cos(degrees(45)), s = sin(degrees(45))
        let rightDir = Vec3(c, s, 0), upDir = Vec3(-s, c, 0)
        let f = CalibrationSession.targetFraction
        let axes = PointerAxes.calibrated(right: rightDir * degrees(15) * f, left: rightDir * -degrees(15) * f,
                                          top: upDir * degrees(9) * f, bottom: upDir * -degrees(9) * f,
                                          targetFraction: f)!
        let p = axes.position(of: rightDir * degrees(7.5) + upDir * degrees(-9))
        XCTAssertEqual(p.x, 0.5, accuracy: 1e-9)
        XCTAssertEqual(p.y, -1, accuracy: 1e-9)
    }

    func testCalibrationRejectsTinyOrParallelMotions() {
        let tiny = Vec3(degrees(0.5), 0, 0)
        XCTAssertNil(PointerAxes.calibrated(right: tiny, left: -tiny, top: Vec3(0, degrees(10), 0),
                                            bottom: Vec3(0, -degrees(10), 0), targetFraction: 1))
        let a = Vec3(degrees(10), 0, 0)
        XCTAssertNil(PointerAxes.calibrated(right: a, left: -a, top: a, bottom: -a, targetFraction: 1))
    }

    func testCodableRoundTrip() throws {
        let axes = PointerAxes(right: Vec3(1, 2, 3), up: Vec3(4, 5, 6))
        let data = try JSONEncoder().encode(axes)
        XCTAssertEqual(try JSONDecoder().decode(PointerAxes.self, from: data), axes)
    }
}

final class PointerMapperTests: XCTestCase {
    let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    func testCentreAndEdges() {
        XCTAssertEqual(PointerMapper.point(x: 0, y: 0, in: frame), CGPoint(x: 960, y: 540))
        XCTAssertEqual(PointerMapper.point(x: 1, y: -1, in: frame), CGPoint(x: 1920, y: 0))
    }

    func testClampsToTheScreen() {
        XCTAssertEqual(PointerMapper.point(x: 3, y: 7, in: frame), CGPoint(x: 1920, y: 1080))
    }

    func testInvertFlipsAxes() {
        let p = PointerMapper.point(x: 0.5, y: 0.5, in: frame,
                                    settings: MappingSettings(invertHorizontal: true, invertVertical: true))
        XCTAssertEqual(p, CGPoint(x: 480, y: 270))
    }

    func testOffsetFrameOnSecondScreen() {
        let second = CGRect(x: 1920, y: 0, width: 1280, height: 800)
        XCTAssertEqual(PointerMapper.point(x: 0, y: 0, in: second), CGPoint(x: 2560, y: 400))
    }

    func testRotationThroughAxes() {
        let axes = PointerAxes.defaults(gravity: Vec3(0, 0, -1), sensitivity: .high)
        let p = PointerMapper.point(rotation: Vec3(0, 0, degrees(-6)), axes: axes, in: frame)
        XCTAssertEqual(p.x, 960 + 480, accuracy: 1e-6)  // 6° of the 12° range, to the right
    }
}

final class CalibrationSessionTests: XCTestCase {
    /// Holds each pose still for 1.5 s at 50 Hz, with a quick move in between.
    private func run(_ poses: [Vec3], session: inout CalibrationSession) -> [CalibrationSession.Event] {
        var events: [CalibrationSession.Event] = []
        var t = 0.0
        for pose in poses {
            _ = session.feed(rotation: pose, speed: 2, time: t)  // moving there
            t += 0.02
            for _ in 0..<75 {
                let e = session.feed(rotation: pose, speed: 0.02, time: t)
                if e != .none { events.append(e) }
                t += 0.02
            }
        }
        return events
    }

    func testFullRunProducesAxes() {
        var session = CalibrationSession()
        let f = CalibrationSession.targetFraction
        let r = Vec3(0, 0, -degrees(15) * f), u = Vec3(degrees(9) * f, 0, 0)
        let events = run([.zero, r, -r, u, -u], session: &session)
        XCTAssertEqual(events.count, 5)
        XCTAssertEqual(events.first, .advanced(to: .right, recenter: true))
        XCTAssertEqual(events[1], .advanced(to: .left, recenter: false))
        guard case let .finished(.head(axes)) = events.last else { return XCTFail("did not finish: \(events)") }
        assertEqual(axes.right, Vec3(0, 0, -degrees(15)))
        assertEqual(axes.up, Vec3(degrees(9), 0, 0))
    }

    func testStayingAtTheCentreDoesNotCountAsAnEdge() {
        var session = CalibrationSession()
        let events = run([.zero, .zero, .zero], session: &session)
        XCTAssertEqual(events, [.advanced(to: .right, recenter: true)])
        XCTAssertEqual(session.step, .right)
    }

    func testHoldProgressFillsWhileStillAndResetsOnMove() {
        var session = CalibrationSession()
        var t = 0.0
        var last = 0.0
        for _ in 0..<40 {  // 0.8 s still: fills steadily but isn't captured yet (min step time 1 s)
            XCTAssertEqual(session.feed(rotation: .zero, speed: 0.02, time: t), .none)
            XCTAssertGreaterThanOrEqual(session.holdProgress, last)
            last = session.holdProgress
            t += 0.02
        }
        XCTAssertEqual(last, 0.78, accuracy: 0.03)
        _ = session.feed(rotation: .zero, speed: 1, time: t)
        XCTAssertEqual(session.holdProgress, 0)
    }

    func testMovingHeadIsNotCaptured() {
        var session = CalibrationSession()
        for i in 0..<200 {
            XCTAssertEqual(session.feed(rotation: .zero, speed: 0.5, time: Double(i) / 50), .none)
        }
    }

    func testSlowDriftIsNotCaptured() {
        var session = CalibrationSession()
        _ = run([.zero], session: &session)
        // Creep toward the right target at 4°/s: below the speed limit, but never held.
        var t = 100.0
        for i in 0..<100 {
            let e = session.feed(rotation: Vec3(0, 0, -degrees(4) * Double(i) / 50), speed: degrees(4), time: t)
            XCTAssertEqual(e, .none)
            t += 0.02
        }
    }

    func testParallelMotionsFail() {
        var session = CalibrationSession()
        let a = Vec3(0, 0, degrees(10))
        let events = run([.zero, a, -a, a, -a], session: &session)
        guard case .failed = events.last else { return XCTFail("expected failure: \(events)") }
    }
}

final class OneEuroFilterTests: XCTestCase {
    func testFirstValuePassesThrough() {
        var f = Smoothing.lightest.makeFilter()
        XCTAssertEqual(f.filter(100, time: 0), 100)
    }

    func testJitterWhileStillIsDamped() {
        var f = Smoothing.lightest.makeFilter()
        _ = f.filter(500, time: 0)
        var maxDeviation = 0.0
        for i in 1...200 {
            let noisy = 500 + (i.isMultiple(of: 2) ? 6.0 : -6.0)
            maxDeviation = max(maxDeviation, abs(f.filter(noisy, time: Double(i) / 50) - 500))
        }
        XCTAssertLessThan(maxDeviation, 3)  // ±6 pt of jitter in, less than half of it out
    }

    func testFastMovementFollowsQuickly() {
        var f = Smoothing.lightest.makeFilter()
        _ = f.filter(0, time: 0)
        var out = 0.0
        // Sweep 1000 pt in 0.2 s, then hold.
        for i in 1...10 { out = f.filter(Double(i) * 100, time: Double(i) / 50) }
        for i in 11...20 { out = f.filter(1000, time: Double(i) / 50) }
        XCTAssertGreaterThan(out, 950)
    }

    func testNonIncreasingTimeKeepsLastValue() {
        var f = Smoothing.lightest.makeFilter()
        _ = f.filter(10, time: 1)
        XCTAssertEqual(f.filter(99, time: 1), 10)
    }

    func testRandomSensorNoiseStaysSmall() {
        // Uniform sensor-like noise (±6.5 pt per sample at 50 Hz): the noise gate must keep
        // the bandwidth at its minimum instead of letting the noise open it, so the dot stays
        // well inside the noise band while it is still.
        var seed: UInt64 = 42
        func noise() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) % 1000) / 1000 * 2 - 1
        }
        var medium = Smoothing.lightest.makeFilter()
        var strong = Smoothing.strong.makeFilter()
        _ = medium.filter(500, time: 0)
        _ = strong.filter(500, time: 0)
        var mediumSquares = 0.0, maxStrong = 0.0
        for i in 1...400 {
            let noisy = 500 + noise() * 6.5
            let m = medium.filter(noisy, time: Double(i) / 50)
            let s = strong.filter(noisy, time: Double(i) / 50)
            mediumSquares += (m - 500) * (m - 500)
            maxStrong = max(maxStrong, abs(s - 500))
        }
        XCTAssertLessThan((mediumSquares / 400).squareRoot(), 1.3)
        XCTAssertLessThan(maxStrong, 2.5)
    }

    func testEachStepIsSteadierThanTheOneBefore() {
        func response(_ s: Smoothing) -> Double {
            var f = s.makeFilter(), out = 0.0
            // A tremor of 6 pt at 5 Hz: how much of it is left.
            for i in 0..<400 {
                let y = f.filter(6 * sin(2 * .pi * 5 * Double(i) / 50), time: Double(i) / 50)
                if i > 100 { out = max(out, abs(y)) }
            }
            return out
        }
        let left = Smoothing.allCases.map(response)
        for (a, b) in zip(left, left.dropFirst()) { XCTAssertLessThanOrEqual(b, a + 1e-9) }
        XCTAssertLessThan(left.last!, left.first! / 2)
    }

    func testEveryStepArrivesSoonAfterASweep() {
        for step in Smoothing.allCases {
            var f = step.makeFilter(), out = 0.0
            for i in 0...10 { out = f.filter(Double(i) * 100, time: Double(i) / 50) }
            for i in 11...35 { out = f.filter(1000, time: Double(i) / 50) }  // half a second later
            XCTAssertGreaterThan(out, 950, "step \(step.rawValue)")
        }
    }

    func testSmoothingFeelsTheSameOnASmallerScreen() {
        var big = Smoothing.medium.makeFilter(screenWidth: 3440), small = Smoothing.medium.makeFilter(screenWidth: 1720)
        for i in 0..<50 {
            let t = Double(i) / 50, x = 800 * sin(3 * t)
            XCTAssertEqual(big.filter(x, time: t) / 2, small.filter(x / 2, time: t), accuracy: 1e-9)
        }
    }

    func testStepsGoRound() {
        XCTAssertEqual(Smoothing.lightest.next, .light)
        XCTAssertEqual(Smoothing.strongest.next, .lightest)
    }
}

final class SlideshowDisplayPickerTests: XCTestCase {
    let laptop = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 1512, height: 982), isBuiltin: true)
    let projector = DisplayInfo(id: 2, bounds: CGRect(x: 1512, y: 0, width: 1920, height: 1080), isBuiltin: false)

    func testNoPowerPointWindowsMeansNoPick() {
        XCTAssertNil(SlideshowDisplayPicker.pick(displays: [laptop, projector], windowBounds: []))
    }

    func testEditingWindowDoesNotCount() {
        let editing = CGRect(x: 0, y: 25, width: 1512, height: 957)  // below the menu bar
        XCTAssertNil(SlideshowDisplayPicker.pick(displays: [laptop, projector], windowBounds: [editing]))
    }

    func testSlideshowOnLaptopOnly() {
        XCTAssertEqual(SlideshowDisplayPicker.pick(displays: [laptop], windowBounds: [laptop.bounds]), 1)
    }

    func testPresenterViewPrefersTheExternalDisplay() {
        let picked = SlideshowDisplayPicker.pick(displays: [laptop, projector],
                                                 windowBounds: [laptop.bounds, projector.bounds])
        XCTAssertEqual(picked, 2)
    }

    func testSlightlyLargerWindowStillCounts() {
        let window = projector.bounds.insetBy(dx: -1, dy: -1)
        XCTAssertEqual(SlideshowDisplayPicker.pick(displays: [laptop, projector], windowBounds: [window]), 2)
    }
}

/// An arm pointing at azimuth `az` and elevation `el` (radians), starting along +y, holding the
/// AirPod with `grip` (the AirPod's orientation relative to the arm), while the person faces
/// `facing` (a turn around the vertical).
private func armPose(az: Double, el: Double, grip: Quat = .identity, twist: Double = 0,
                     facing: Double = 0) -> Quat {
    Quat(axis: Vec3(0, 0, 1), angle: facing + az) * Quat(axis: Vec3(1, 0, 0), angle: el)
        * Quat(axis: Vec3(0, 1, 0), angle: twist) * grip
}

final class BeamCalibrationTests: XCTestCase {
    let f = CalibrationSession.targetFraction
    let halfWidth = degrees(30), halfHeight = degrees(18)
    let oddGrip = Quat(axis: Vec3(0.3, -0.8, 0.5), angle: degrees(70))

    private func calibrate(grip: Quat, facing: Double = 0) -> BeamCalibration? {
        let a = halfWidth * f, e = halfHeight * f
        return BeamCalibration.calibrated(
            center: armPose(az: 0, el: 0, grip: grip, facing: facing),
            topLeft: armPose(az: a, el: e, grip: grip, facing: facing),
            topRight: armPose(az: -a, el: e, grip: grip, facing: facing),
            bottomRight: armPose(az: -a, el: -e, grip: grip, facing: facing),
            bottomLeft: armPose(az: a, el: -e, grip: grip, facing: facing),
            targetFraction: f)
    }

    func testPointingHalfwayLandsHalfway() throws {
        let beam = try XCTUnwrap(calibrate(grip: oddGrip))
        let p = beam.position(attitude: armPose(az: -halfWidth / 2, el: halfHeight / 2, grip: oddGrip),
                              reference: armPose(az: 0, el: 0, grip: oddGrip))
        XCTAssertEqual(p.x, 0.5, accuracy: 1e-6)
        XCTAssertEqual(p.y, 0.5, accuracy: 1e-6)
    }

    func testTwistingBetweenTheFingersDoesNotMoveTheDot() throws {
        let beam = try XCTUnwrap(calibrate(grip: oddGrip))
        let reference = armPose(az: 0, el: 0, grip: oddGrip)
        let straight = beam.position(attitude: armPose(az: degrees(-8), el: degrees(5), grip: oddGrip),
                                     reference: reference)
        let twisted = beam.position(attitude: armPose(az: degrees(-8), el: degrees(5), grip: oddGrip,
                                                      twist: degrees(40)),
                                    reference: reference)
        XCTAssertEqual(straight.x, twisted.x, accuracy: 1e-9)
        XCTAssertEqual(straight.y, twisted.y, accuracy: 1e-9)
    }

    func testSmallWristJitterMovesTheDotOnlyALittle() throws {
        // 2° of jitter against a 30° arm swing to the edge: about 7% of half the screen.
        let beam = try XCTUnwrap(calibrate(grip: oddGrip))
        let p = beam.position(attitude: armPose(az: degrees(-2), el: 0, grip: oddGrip),
                              reference: armPose(az: 0, el: 0, grip: oddGrip))
        XCTAssertEqual(p.x, 2.0 / 30, accuracy: 1e-6)
    }

    func testFacingAnotherWayAfterRecenteringStillWorks() throws {
        let beam = try XCTUnwrap(calibrate(grip: oddGrip))
        // Calibrated facing one way; now the world frame has drifted or the body turned by 50°.
        let facing = degrees(50)
        let p = beam.position(attitude: armPose(az: halfWidth * f, el: -halfHeight * f, grip: oddGrip, facing: facing),
                              reference: armPose(az: 0, el: 0, grip: oddGrip, facing: facing))
        XCTAssertEqual(p.x, -f, accuracy: 1e-6)
        XCTAssertEqual(p.y, -f, accuracy: 1e-6)
    }

    func testEachCornerMapsToItsTargetWhenStandingOffToTheSide() throws {
        // Off to one side the screen is a trapezoid in angles: the corners differ in reach.
        let center = armPose(az: 0, el: 0)
        let tl = armPose(az: degrees(20), el: degrees(14)), tr = armPose(az: degrees(-35), el: degrees(10))
        let br = armPose(az: degrees(-35), el: degrees(-9)), bl = armPose(az: degrees(20), el: degrees(-13))
        let beam = try XCTUnwrap(BeamCalibration.calibrated(center: center, topLeft: tl, topRight: tr,
                                                            bottomRight: br, bottomLeft: bl, targetFraction: f))
        for (pose, target) in [(tl, (-f, f)), (tr, (f, f)), (br, (f, -f)), (bl, (-f, -f))] {
            let p = beam.position(attitude: pose, reference: center)
            XCTAssertEqual(p.x, target.0, accuracy: 1e-6)
            XCTAssertEqual(p.y, target.1, accuracy: 1e-6)
        }
    }

    func testTheMiddleStaysTheMiddleWhenTheArmSwingsUnevenly() throws {
        // A real calibration (3440 × 1440): the arm drops much further than it rises. The corners
        // alone put the middle 308 points too high.
        let center = armPose(az: 0, el: 0)
        let poses = [(40.7, 11.2), (-36.8, 8.1), (-39.7, -28.8), (27.4, -20.7)].map { armPose(az: degrees($0.0), el: degrees($0.1)) }
        let beam = try XCTUnwrap(BeamCalibration.calibrated(center: center, topLeft: poses[0], topRight: poses[1],
                                                            bottomRight: poses[2], bottomLeft: poses[3], targetFraction: f))
        let middle = beam.position(attitude: center, reference: center)
        XCTAssertEqual(middle.x, 0, accuracy: 1e-9)
        XCTAssertEqual(middle.y, 0, accuracy: 1e-9)
        for (pose, target) in zip(poses, [(-f, f), (f, f), (f, -f), (-f, -f)]) {
            let p = beam.position(attitude: pose, reference: center)
            XCTAssertEqual(p.x, target.0, accuracy: 1e-6)
            XCTAssertEqual(p.y, target.1, accuracy: 1e-6)
        }
        // Raising the arm always raises the dot, without jumps.
        var last = -Double.infinity
        for el in stride(from: -35.0, through: 20, by: 0.5) {
            let y = beam.position(attitude: armPose(az: 0, el: degrees(el)), reference: center).y
            XCTAssertGreaterThanOrEqual(y, last - 1e-9)
            if last.isFinite { XCTAssertLessThan(y - last, 0.05) }
            last = y
        }
    }

    func testPointingFarOffScreenStaysOnThatSide() throws {
        let beam = try XCTUnwrap(calibrate(grip: oddGrip))
        let p = beam.position(attitude: armPose(az: degrees(-120), el: degrees(60), grip: oddGrip),
                              reference: armPose(az: 0, el: 0, grip: oddGrip))
        XCTAssertGreaterThan(p.x, 0.9)
        XCTAssertGreaterThan(p.y, 0.9)
    }

    func testBarelyMovingFails() {
        let tiny = degrees(1)
        XCTAssertNil(BeamCalibration.calibrated(
            center: armPose(az: 0, el: 0), topLeft: armPose(az: tiny, el: tiny),
            topRight: armPose(az: -tiny, el: tiny), bottomRight: armPose(az: -tiny, el: -tiny),
            bottomLeft: armPose(az: tiny, el: -tiny), targetFraction: f))
    }

    func testCodableRoundTrip() throws {
        let beam = try XCTUnwrap(calibrate(grip: oddGrip))
        let decoded = try JSONDecoder().decode(BeamCalibration.self, from: JSONEncoder().encode(beam))
        XCTAssertEqual(decoded, beam)
    }
}

final class AirMouseTests: XCTestCase {
    /// Turns from the last pose to `to` (degrees, right and up) in `seconds`, at 50 Hz.
    private struct Hand {
        var mouse = AirMouse(beam: Vec3(0, 1, 0)), time = 0.0, at = (0.0, 0.0), twist = 0.0
        mutating func turn(to: (Double, Double), twist newTwist: Double? = nil, in seconds: Double) {
            let from = at, oldTwist = twist, n = Int(seconds * 50)
            for i in 0...n {
                let u = Double(i) / Double(n)
                at = (from.0 + (to.0 - from.0) * u, from.1 + (to.1 - from.1) * u)
                twist = oldTwist + ((newTwist ?? oldTwist) - oldTwist) * u
                _ = mouse.move(attitude: armPose(az: degrees(-at.0), el: degrees(at.1), twist: degrees(twist)), time: time, aspect: 16.0 / 9)
                time += 0.02
            }
        }
    }

    func testTurningRightAndUpMovesTheDotRightAndUp() {
        var hand = Hand()
        hand.turn(to: (10, 0), in: 1)
        XCTAssertGreaterThan(hand.mouse.position.x, 0.05)
        XCTAssertEqual(hand.mouse.position.y, 0, accuracy: 1e-6)
        hand.mouse.place()
        hand.turn(to: (10, 8), in: 1)
        XCTAssertGreaterThan(hand.mouse.position.y, 0.05)
        XCTAssertEqual(hand.mouse.position.x, 0, accuracy: 1e-6)
    }

    func testAQuickTurnGoesMuchFurtherThanASlowOne() {
        var slow = Hand(), quick = Hand()
        slow.turn(to: (10, 0), in: 4)
        quick.turn(to: (10, 0), in: 0.12)
        XCTAssertGreaterThan(quick.mouse.position.x, 2 * slow.mouse.position.x)
    }

    func testTwistingDoesNotMoveTheDot() {
        var hand = Hand()
        hand.turn(to: (0, 0), twist: 60, in: 0.5)
        XCTAssertEqual(hand.mouse.position.x, 0, accuracy: 1e-6)
        XCTAssertEqual(hand.mouse.position.y, 0, accuracy: 1e-6)
    }

    func testTurningBackFromAnEdgeMovesTheDotAtOnce() {
        var hand = Hand()
        hand.turn(to: (120, 0), in: 1)
        XCTAssertEqual(hand.mouse.position.x, 1)
        hand.turn(to: (110, 0), in: 0.5)
        XCTAssertLessThan(hand.mouse.position.x, 0.95)
    }

    func testTheDotStaysWhenTheMotionHadAGap() {
        var hand = Hand()
        hand.turn(to: (5, 0), in: 1)
        let before = hand.mouse.position
        hand.time += 1
        hand.at = (60, 20)
        hand.turn(to: (60, 20), in: 0.1)
        XCTAssertEqual(hand.mouse.position.x, before.x, accuracy: 1e-9)
        XCTAssertEqual(hand.mouse.position.y, before.y, accuracy: 1e-9)
    }
}

final class HandCalibrationSessionTests: XCTestCase {
    func testCornerRunProducesABeamCalibration() {
        var session = CalibrationSession(handHeld: true)
        XCTAssertEqual(session.steps, [.center, .topLeft, .topRight, .bottomRight, .bottomLeft])
        let f = CalibrationSession.targetFraction
        let a = degrees(30) * f, e = degrees(18) * f
        let poses = [(0.0, 0.0), (a, e), (-a, e), (-a, -e), (a, -e)].map { armPose(az: $0.0, el: $0.1) }
        let center = poses[0]
        var events: [CalibrationSession.Event] = []
        var t = 0.0
        for pose in poses {
            _ = session.feed(rotation: pose.relative(to: center), attitude: pose, speed: 2, time: t)
            t += 0.02
            for _ in 0..<75 {
                let event = session.feed(rotation: pose.relative(to: center), attitude: pose, speed: 0.02, time: t)
                if event != .none { events.append(event) }
                t += 0.02
            }
        }
        guard case let .finished(.hand(beam)) = events.last else { return XCTFail("did not finish: \(events)") }
        let p = beam.position(attitude: armPose(az: degrees(-15), el: 0), reference: center)
        XCTAssertEqual(p.x, 0.5, accuracy: 1e-6)
    }
}
