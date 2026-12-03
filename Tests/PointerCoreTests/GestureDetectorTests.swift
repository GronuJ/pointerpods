import XCTest
@testable import PointerCore

final class GestureDetectorTests: XCTestCase {
    /// A 50 Hz sample: acceleration (g), rotation speed and its part around the vertical (rad/s).
    private typealias S = (a: Double, r: Double, v: Double)

    private func run(_ samples: [S], start: Double = 0) -> [(Double, GestureDetector.Gesture)] {
        var detector = GestureDetector()
        var out: [(Double, GestureDetector.Gesture)] = []
        for (i, s) in samples.enumerated() {
            let t = start + Double(i) * 0.02
            if let g = detector.feed(acceleration: s.a, rotation: s.r, vertical: s.v, time: t) { out.append((t, g)) }
        }
        return out
    }

    private func quiet(_ n: Int) -> [S] { Array(repeating: (0.05, 0.5, 0.1), count: n) }
    private let strongTap: [S] = [(1.6, 0.5, 0), (0.9, 0.6, 0)]
    /// A soft tap that builds up over a few samples, like the second tap in the recordings.
    private let softTap: [S] = [(0.3, 0.4, 0), (0.45, 0.4, 0), (0.6, 0.6, 0), (0.35, 1.1, 0)]
    private func flick(_ direction: GestureDetector.Direction) -> [S] {
        let sign = direction == .right ? -1.0 : 1.0
        return [(1.0, 5, 3 * sign), (2.5, 11, 8 * sign), (3.0, 14, 10 * sign), (2.0, 12, 9 * sign),
                (1.0, 6, 4 * sign), (0.4, 3, 1 * sign)]
    }

    func testAStrongAndASoftTapAreADoubleTap() {
        XCTAssertEqual(run(quiet(10) + softTap + quiet(6) + strongTap + quiet(10)).map(\.1), [.doubleTap])
        XCTAssertEqual(run(quiet(10) + strongTap + quiet(8) + softTap + quiet(10)).map(\.1), [.doubleTap])
    }

    func testOneTapIsNothing() {
        XCTAssertTrue(run(quiet(10) + strongTap + quiet(50)).isEmpty)
    }

    func testTwoSlowTapsAreNothing() {
        XCTAssertTrue(run(quiet(10) + strongTap + quiet(40) + strongTap + quiet(10)).isEmpty)
    }

    func testTwoSoftBumpsAreNoDoubleTap() {
        // Talking and gesturing gives many soft bumps; one of the two must be a sharp spike.
        XCTAssertTrue(run(quiet(10) + softTap + quiet(6) + softTap + quiet(10)).isEmpty)
    }

    func testTapsWhileTurningAreNoDoubleTap() {
        let turning: [S] = Array(repeating: (0.1, 6, 2), count: 4)
        XCTAssertTrue(run(quiet(10) + turning + strongTap + turning + quiet(4) + strongTap + quiet(10)).isEmpty)
    }

    func testFlickDirection() {
        XCTAssertEqual(run(quiet(10) + flick(.right) + quiet(30)).map(\.1), [.flick(.right)])
        XCTAssertEqual(run(quiet(10) + flick(.left) + quiet(30)).map(\.1), [.flick(.left)])
    }

    func testAWristRollIsNoFlick() {
        // As fast as a flick, but mostly around the forearm rather than the vertical.
        let roll: [S] = Array(repeating: (0.5, 9, 4.7), count: 12)
        XCTAssertTrue(run(quiet(10) + roll + quiet(20)).isEmpty)
    }

    func testFlickAndSwingBackIsOneFlick() {
        let back = flick(.left).map { ($0.a * 0.7, $0.r * 0.8, $0.v * 0.8) }
        XCTAssertEqual(run(quiet(10) + flick(.right) + quiet(3) + back + quiet(30)).map(\.1), [.flick(.right)])
    }

    func testOneLongFastTurnIsOneFlick() {
        let longTurn: [S] = Array(repeating: (2.0, 20, -15), count: 60)
        XCTAssertEqual(run(quiet(10) + longTurn + quiet(20)).map(\.1), [.flick(.right)])
    }

    func testTwoSeparateFlicksAreTwoFlicks() {
        XCTAssertEqual(run(quiet(10) + flick(.left) + quiet(60) + flick(.left) + quiet(20)).map(\.1),
                       [.flick(.left), .flick(.left)])
    }

    func testWobbleRightAfterADoubleTapIsNoFlick() {
        let wobble: [S] = [(0.3, 16, 10), (0.3, 18, 12), (0.2, 17, 11), (0.1, 4, 1)]
        XCTAssertEqual(run(quiet(10) + strongTap + quiet(8) + softTap + wobble + quiet(20)).map(\.1), [.doubleTap])
    }

    func testFullVectorsGiveTheVerticalPart() {
        // Gravity along -z in the device frame: up is +z. Turning around +z is turning left.
        var detector = GestureDetector()
        var found: [GestureDetector.Gesture] = []
        for i in 0..<40 {
            let r = (10...12).contains(i) ? Vec3(1, 0, 10) : Vec3(0, 0, 0.1)
            if let g = detector.feed(acceleration: Vec3(0, 0, 0.05), rotationRate: r,
                                     gravity: Vec3(0, 0, -1), time: Double(i) * 0.02) { found.append(g) }
        }
        XCTAssertEqual(found, [.flick(.left)])
    }

    // MARK: - Recordings

    private struct Recording {
        var gestures: [(Double, GestureDetector.Gesture)]
        /// (prompt, label, start, end) of each NOW window.
        var windows: [(Int, String, Double, Double)]

        /// The gestures seen while a prompt was showing (from 0.3 s before until 1 s after).
        func seen(in w: (Int, String, Double, Double)) -> [GestureDetector.Gesture] {
            gestures.filter { $0.0 >= w.2 - 0.3 && $0.0 <= w.3 + 1.0 }.map(\.1)
        }
    }

    private func replay(_ name: String) throws -> Recording {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "csv", subdirectory: "Fixtures"))
        var detector = GestureDetector()
        var gestures: [(Double, GestureDetector.Gesture)] = []
        var windows: [(Int, String, Double, Double)] = []
        for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
            if line.hasPrefix("#") || line.hasPrefix("uptime") { continue }
            let c = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard c.count == 13, let t = Double(c[0]), let prompt = Int(c[2]) else { continue }
            let v = c[4...].compactMap(Double.init)
            if let g = detector.feed(acceleration: Vec3(v[0], v[1], v[2]), rotationRate: Vec3(v[3], v[4], v[5]),
                                     gravity: Vec3(v[6], v[7], v[8]), time: t) { gestures.append((t, g)) }
            if c[3] == "now" {
                if let last = windows.last, last.0 == prompt { windows[windows.count - 1].3 = t }
                else { windows.append((prompt, c[1], t, t)) }
            }
        }
        return Recording(gestures: gestures, windows: windows)
    }

    /// Part 1: 10 s of pointing, then 5 double taps, 5 flicks right, 5 flicks left. All found,
    /// each exactly once and the right way, and nothing else anywhere in the recording.
    func testRecordedGestures() throws {
        let rec = try replay("hand-gestures-part1")
        let expected: [String: GestureDetector.Gesture] =
            ["double_tap": .doubleTap, "flick_right": .flick(.right), "flick_left": .flick(.left)]
        var counted = 0
        for w in rec.windows {
            let seen = rec.seen(in: w)
            if let gesture = expected[w.1] {
                XCTAssertEqual(seen, [gesture], "prompt \(w.0) (\(w.1))")
                counted += 1
            } else {
                XCTAssertEqual(seen, [], "prompt \(w.0) (\(w.1))")
            }
        }
        XCTAssertEqual(counted, 15)
        XCTAssertEqual(rec.gestures.count, 15, "\(rec.gestures)")
    }

    /// Part 2: single taps, fast pointing, wrist rolls, dropping the arm, regripping and talking.
    /// None of it may change a slide.
    func testRecordedNonGesturesTriggerNothing() throws {
        let rec = try replay("hand-gestures-part2")
        XCTAssertEqual(Set(rec.windows.map(\.1)),
                       ["single_tap", "fast_point", "wrist_roll", "arm_drop", "regrip", "talking"])
        XCTAssertTrue(rec.gestures.isEmpty, "\(rec.gestures)")
    }

    /// The first recording (rotation speed only, no direction): 33 s of ordinary pointing
    /// give no gestures.
    func testRecordedPointingTriggersNothing() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "hand-gestures", withExtension: "csv",
                                                  subdirectory: "Fixtures"))
        var detector = GestureDetector()
        var found: [(Double, GestureDetector.Gesture)] = []
        for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
            let v = line.split(separator: ",").compactMap { Double($0) }
            guard v.count == 3, v[0] < 33.5 else { continue }
            if let g = detector.feed(acceleration: v[1], rotation: v[2], vertical: 0, time: v[0]) { found.append((v[0], g)) }
        }
        XCTAssertTrue(found.isEmpty, "\(found)")
    }
}
