import XCTest
@testable import PointerCore

final class GestureDetectorTests: XCTestCase {
    /// Feeds 50 Hz samples (acceleration g, rotation rad/s) and collects (time, gesture).
    private func run(_ samples: [(Double, Double)], start: Double = 0) -> [(Double, GestureDetector.Gesture)] {
        var detector = GestureDetector()
        var out: [(Double, GestureDetector.Gesture)] = []
        for (i, s) in samples.enumerated() {
            let t = start + Double(i) * 0.02
            if let g = detector.feed(acceleration: s.0, rotation: s.1, time: t) { out.append((t, g)) }
        }
        return out
    }

    private func quiet(_ n: Int) -> [(Double, Double)] { Array(repeating: (0.05, 0.5), count: n) }
    private let tap: [(Double, Double)] = [(1.5, 5), (0.4, 2)]

    func testTwoQuickTapsAreADoubleTap() {
        let gestures = run(quiet(10) + tap + quiet(8) + tap + quiet(10)).map(\.1)
        XCTAssertEqual(gestures, [.tap, .doubleTap])
    }

    func testTwoSlowTapsAreJustTaps() {
        let gestures = run(quiet(10) + tap + quiet(50) + tap + quiet(10)).map(\.1)
        XCTAssertEqual(gestures, [.tap, .tap])
    }

    func testAGradualSwingIsNoTap() {
        // Acceleration building up over several samples, like moving the arm.
        let swing: [(Double, Double)] = [(0.4, 3), (0.9, 5), (1.4, 6), (2.1, 7), (2.2, 6), (1.2, 4), (0.5, 2)]
        XCTAssertTrue(run(quiet(10) + swing + quiet(10)).isEmpty)
    }

    func testAFlickIsNotTakenForATap() {
        let flick: [(Double, Double)] = [(1.0, 5), (1.7, 11), (2.8, 20), (4.9, 27), (7.0, 27), (5.6, 21), (3.9, 17), (0.5, 3)]
        XCTAssertEqual(run(quiet(10) + flick + quiet(30)).map(\.1), [.flick])
    }

    func testWobbleRightAfterADoubleTapIsNoFlick() {
        // Seen live: a double tap, then the AirPod wobbling fast for a moment, was also a flick.
        let wobble: [(Double, Double)] = [(0.3, 16), (0.3, 18), (0.2, 17), (0.1, 4)]
        let gestures = run(quiet(10) + tap + quiet(8) + tap + wobble + quiet(20)).map(\.1)
        XCTAssertEqual(gestures, [.tap, .doubleTap])
    }

    func testOneLongFastTurnIsOneFlick() {
        // Seen live: flicks firing twice, 0.8 s apart, during one long movement.
        let longTurn = Array(repeating: (2.0, 20.0), count: 60)
        XCTAssertEqual(run(quiet(10) + longTurn + quiet(20)).map(\.1), [.flick])
    }

    func testTwoSeparateFlicksAreTwoFlicks() {
        let flick: [(Double, Double)] = [(1.0, 5), (2.8, 20), (4.9, 27), (5.6, 21), (0.5, 3)]
        XCTAssertEqual(run(quiet(10) + flick + quiet(30) + flick + quiet(20)).map(\.1), [.flick, .flick])
    }

    /// Replays a real recording: pointing around, three double taps, three flicks.
    func testRecordedHandGestures() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "hand-gestures", withExtension: "csv",
                                                  subdirectory: "Fixtures"))
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
            .filter { !$0.hasPrefix("#") && !$0.hasPrefix("t,") }
        var detector = GestureDetector()
        var found: [(Double, GestureDetector.Gesture)] = []
        for line in lines {
            let v = line.split(separator: ",").compactMap { Double($0) }
            guard v.count == 3 else { continue }
            if let g = detector.feed(acceleration: v[1], rotation: v[2], time: v[0]) { found.append((v[0], g)) }
        }
        let doubleTaps = found.filter { $0.1 == .doubleTap }.map(\.0)
        let flicks = found.filter { $0.1 == .flick }.map(\.0)
        XCTAssertEqual(doubleTaps.count, 3, "\(found)")
        XCTAssertEqual(flicks.count, 3, "\(found)")
        for (got, expected) in zip(doubleTaps, [33.9, 35.5, 36.95]) { XCTAssertEqual(got, expected, accuracy: 0.1) }
        for (got, expected) in zip(flicks, [39.5, 41.65, 43.75]) { XCTAssertEqual(got, expected, accuracy: 0.1) }
        // Nothing at all during the 33 s of ordinary pointing before the first tap.
        XCTAssertTrue(found.allSatisfy { $0.0 > 33.5 }, "\(found)")
    }
}
