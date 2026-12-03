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
        guard case let .finished(axes) = events.last else { return XCTFail("did not finish: \(events)") }
        assertEqual(axes.right, Vec3(0, 0, -degrees(15)))
        assertEqual(axes.up, Vec3(degrees(9), 0, 0))
    }

    func testStayingAtTheCentreDoesNotCountAsAnEdge() {
        var session = CalibrationSession()
        let events = run([.zero, .zero, .zero], session: &session)
        XCTAssertEqual(events, [.advanced(to: .right, recenter: true)])
        XCTAssertEqual(session.step, .right)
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
        var f = Smoothing.medium.makeFilter()
        XCTAssertEqual(f.filter(100, time: 0), 100)
    }

    func testJitterWhileStillIsDamped() {
        var f = Smoothing.medium.makeFilter()
        _ = f.filter(500, time: 0)
        var maxDeviation = 0.0
        for i in 1...200 {
            let noisy = 500 + (i.isMultiple(of: 2) ? 6.0 : -6.0)
            maxDeviation = max(maxDeviation, abs(f.filter(noisy, time: Double(i) / 50) - 500))
        }
        XCTAssertLessThan(maxDeviation, 3)  // ±6 pt of jitter in, less than half of it out
    }

    func testFastMovementFollowsQuickly() {
        var f = Smoothing.medium.makeFilter()
        _ = f.filter(0, time: 0)
        var out = 0.0
        // Sweep 1000 pt in 0.2 s, then hold.
        for i in 1...10 { out = f.filter(Double(i) * 100, time: Double(i) / 50) }
        for i in 11...20 { out = f.filter(1000, time: Double(i) / 50) }
        XCTAssertGreaterThan(out, 950)
    }

    func testNonIncreasingTimeKeepsLastValue() {
        var f = Smoothing.light.makeFilter()
        _ = f.filter(10, time: 1)
        XCTAssertEqual(f.filter(99, time: 1), 10)
    }

    func testStrongerSmoothingIsSteadier() {
        func lag(_ s: Smoothing) -> Double {
            var f = s.makeFilter()
            _ = f.filter(0, time: 0)
            return f.filter(10, time: 0.02)
        }
        XCTAssertLessThan(lag(.strong), lag(.medium))
        XCTAssertLessThan(lag(.medium), lag(.light))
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
