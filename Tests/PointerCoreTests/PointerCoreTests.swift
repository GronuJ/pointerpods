import CoreGraphics
import XCTest
@testable import PointerCore

final class PointerMapperTests: XCTestCase {
    let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let settings = MappingSettings(sensitivity: .medium)

    private func degrees(_ d: Double) -> Double { d * .pi / 180 }

    func testCentredHeadPointsAtCentre() {
        let p = PointerMapper.point(yaw: 0, pitch: 0, in: frame, settings: settings)
        XCTAssertEqual(p, CGPoint(x: 960, y: 540))
    }

    func testTurningLeftMovesLeftAndTiltingUpMovesUp() {
        let p = PointerMapper.point(yaw: degrees(10), pitch: degrees(6), in: frame, settings: settings)
        XCTAssertEqual(p.x, 960 - 480, accuracy: 0.001)  // half of the 20° range = half of half the width
        XCTAssertEqual(p.y, 540 + 270, accuracy: 0.001)  // AppKit y grows upwards
    }

    func testFullRangeReachesTheEdgesAndStaysThere() {
        let edge = PointerMapper.point(yaw: degrees(-20), pitch: degrees(-12), in: frame, settings: settings)
        XCTAssertEqual(edge.x, 1920, accuracy: 0.001)
        XCTAssertEqual(edge.y, 0, accuracy: 0.001)
        let beyond = PointerMapper.point(yaw: degrees(-70), pitch: degrees(-50), in: frame, settings: settings)
        XCTAssertEqual(beyond, edge)
    }

    func testInvertFlipsAxes() {
        var inverted = settings
        inverted.invertHorizontal = true
        inverted.invertVertical = true
        let p = PointerMapper.point(yaw: degrees(10), pitch: degrees(6), in: frame, settings: inverted)
        XCTAssertEqual(p.x, 960 + 480, accuracy: 0.001)
        XCTAssertEqual(p.y, 540 - 270, accuracy: 0.001)
    }

    func testHigherSensitivityNeedsLessHeadMovement() {
        let medium = PointerMapper.point(yaw: degrees(-6), pitch: 0, in: frame, settings: settings)
        let high = PointerMapper.point(yaw: degrees(-6), pitch: 0, in: frame,
                                       settings: MappingSettings(sensitivity: .high))
        XCTAssertGreaterThan(high.x, medium.x)
    }

    func testOffsetFrameOnSecondScreen() {
        let second = CGRect(x: 1920, y: 0, width: 1280, height: 800)
        let p = PointerMapper.point(yaw: 0, pitch: 0, in: second, settings: settings)
        XCTAssertEqual(p, CGPoint(x: 2560, y: 400))
    }

    func testYawWrapsAroundInsteadOfJumping() {
        // Just past +180° is the same as just under -180°: a small turn, not a full sweep.
        XCTAssertEqual(PointerMapper.wrapAngle(.pi + 0.1), -.pi + 0.1, accuracy: 1e-9)
        XCTAssertEqual(PointerMapper.wrapAngle(-.pi - 0.1), .pi - 0.1, accuracy: 1e-9)
        XCTAssertEqual(PointerMapper.wrapAngle(0.3), 0.3, accuracy: 1e-9)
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
