import XCTest
@testable import PointerCore

final class DotPlaybackTests: XCTestCase {
    func testNothingBeforeTheFirstSample() {
        XCTAssertNil(DotPlayback().position(at: 1))
    }

    /// The dot sweeps at a steady speed, measured at 50 Hz, but the samples arrive in bursts of
    /// three every 60 ms. Drawn at 120 Hz, the dot must still move the same amount every frame:
    /// no stops, no jumps.
    func testBurstySamplesPlayBackAsSteadyMotion() {
        var playback = DotPlayback(maxDelay: 0.12)
        let speed = 600.0  // points per second
        var steps: [Double] = []
        var lastX: Double?
        var sampleIndex = 0
        var frame = 0.0
        while frame < 3 {
            // Deliver every sample whose burst has arrived by this frame.
            while true {
                let t = Double(sampleIndex) * 0.02
                let arrival = (floor(Double(sampleIndex) / 3) * 3 + 2) * 0.02 + 0.03
                guard arrival <= frame else { break }
                playback.push(.init(speed * t, 0), time: t, arrival: arrival)
                sampleIndex += 1
            }
            if frame > 1, let p = playback.position(at: frame) {
                if let lastX { steps.append(p.x - lastX) }
                lastX = p.x
            }
            frame += 1.0 / 120
        }
        let expected = speed / 120
        XCTAssertFalse(steps.isEmpty)
        for step in steps { XCTAssertEqual(step, expected, accuracy: expected * 0.05) }
    }

    /// Steady samples every 20 ms, 15 ms late, read by a 60 Hz display between deliveries:
    /// no frame may run out of samples. And a big offset between the sensor's clock and the
    /// frame clock (here 1000 s) must not matter.
    func testSteadySamplesNeverRunDryAt60Hz() {
        for clockOffset in [0.0, 1000.0] {
            var playback = DotPlayback()
            var next = 0
            var held = 0, frames = 0
            var frame = clockOffset
            while frame < clockOffset + 3 {
                while Double(next) * 0.02 + 0.015 + clockOffset <= frame {
                    let t = Double(next) * 0.02
                    playback.push(.init(t * 300, 0), time: t, arrival: t + 0.015 + clockOffset)
                    next += 1
                }
                if frame > clockOffset + 0.5 {
                    frames += 1
                    if playback.isHolding(at: frame) { held += 1 }
                }
                frame += 1.0 / 60
            }
            XCTAssertEqual(held, 0, "offset \(clockOffset): \(held) of \(frames) frames held")
        }
    }

    /// When samples stop, the dot carries on along its last direction for `maxExtrapolation`
    /// (30 ms at 50 pt per 20 ms = 75 pt), then stands still.
    func testCarriesOnBrieflyThenHoldsWhenSamplesStop() {
        var playback = DotPlayback()
        for i in 0..<10 { playback.push(.init(Double(i) * 50, 0), time: Double(i) * 0.02, arrival: Double(i) * 0.02 + 0.01) }
        XCTAssertEqual(playback.position(at: 5)!.x, 450 + 75, accuracy: 1e-9)
        XCTAssertTrue(playback.isHolding(at: 5))
    }

    /// Gaps a bit longer than the capped delay (pairs of samples every 40 ms, plus the odd 70 ms
    /// gap) keep moving: the short carry-on bridges them, so no frame stands still.
    func testGapsBeyondTheCapAreBridged() {
        var playback = DotPlayback()
        var arrivals: [Double] = []
        var t = 0.0, a = 0.0
        for i in 0..<150 {
            if i % 2 == 0 { a = t + 0.025 + (i % 30 == 0 ? 0.03 : 0) }
            arrivals.append(max(a, t + 0.005))
            t += 0.02
        }
        var next = 0, held = 0
        var frame = 0.5
        while frame < 2.8 {
            while next < arrivals.count, arrivals[next] <= frame {
                let st = Double(next) * 0.02
                playback.push(.init(st * 300, 0), time: st, arrival: arrivals[next])
                next += 1
            }
            if playback.isHolding(at: frame) { held += 1 }
            frame += 1.0 / 120
        }
        XCTAssertLessThanOrEqual(playback.delay, 0.05)
        XCTAssertEqual(held, 0)
    }

    /// With samples every 20 ms, the newest one is 20 ms older than its lateness when the next
    /// arrives, so on-time samples 10 ms late need a 30 ms delay.
    /// With samples every 20 ms, the newest one is 20 ms old when the next arrives, so on-time
    /// samples need a 20 ms delay on top of their fixed latency (the clock offset).
    func testDelayGrowsAtOnceAndShrinksSlowly() {
        var playback = DotPlayback(margin: 0, maxDelay: 1, relax: 1)
        var t = 0.0
        func push(late: Double) { playback.push(.init(0, 0), time: t, arrival: t + late); t += 0.02 }
        for _ in 0..<500 { push(late: 0.01) }
        XCTAssertEqual(playback.clockOffset ?? 0, 0.01, accuracy: 1e-9)
        XCTAssertEqual(playback.delay, 0.02, accuracy: 0.002)
        push(late: 0.08)
        XCTAssertEqual(playback.delay, 0.09, accuracy: 1e-9)
        push(late: 0.01)
        XCTAssertGreaterThan(playback.delay, 0.08)  // not straight back down
        for _ in 0..<500 { push(late: 0.01) }      // 10 s of on-time samples
        XCTAssertEqual(playback.delay, 0.02, accuracy: 0.002)
    }

    func testDelayIsCapped() {
        var playback = DotPlayback(maxDelay: 0.05)
        playback.push(.init(0, 0), time: 0, arrival: 0.01)
        playback.push(.init(0, 0), time: 0.02, arrival: 2)  // after a long stall
        XCTAssertEqual(playback.delay, 0.05)
    }
}
