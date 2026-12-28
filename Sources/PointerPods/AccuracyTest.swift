import Foundation
import PointerCore

/// Measures how well pointing by hand hits: rings appear all over the screen, without the dot, and
/// each is taken once the AirPod has swung over to it and is held still. Saves the motion for
/// tuning, and works out how far the current calibration would have missed each ring.
@MainActor
final class AccuracyTest {
    enum Event { case waiting, holding(Double), next, finished }

    /// The arm must turn at least this far from the last ring (5°, about half the shortest way),
    /// or simply holding still would run through all the rings.
    static let minTurn = 5.0 * .pi / 180

    typealias Target = (x: Double, y: Double)

    /// The middle and the corners, as in the calibration.
    private static let calibrationTargets: [Target] = {
        let f = CalibrationSession.targetFraction
        return [(0, 0), (-f, f), (f, f), (f, -f), (-f, -f)]
    }()

    /// 18 rings: the calibration's, points in between, and the middle again to see the drift.
    static let short: [Target] = {
        let f = CalibrationSession.targetFraction
        return calibrationTargets + [
            (0.45, 0), (-0.45, 0.45), (0, -f), (f, 0), (-0.45, -0.45), (0, 0.45), (-f, 0), (0.45, 0.45),
            (0, f), (0.45, -0.45), (-0.45, 0), (0, -0.45), (0, 0)]
    }()

    /// 50 rings: the calibration's, then one somewhere in each field of an 8 × 5 grid, in random
    /// order. Every run has other places, so more runs show more. The middle comes back after every
    /// eight rings, which tells slow drift from aiming that just varies.
    static func long() -> [Target] {
        // Now and then only near rings are left at the end: then draw again.
        while true { if let targets = drawLong() { return targets } }
    }

    private static func drawLong() -> [Target]? {
        let f = CalibrationSession.targetFraction
        var fields: [Target] = []
        for column in 0..<8 {
            for row in 0..<5 {
                fields.append((x: (Double(column) + .random(in: 0.15...0.85)) / 4 * f - f,
                               y: (Double(row) + .random(in: 0.15...0.85)) / 2.5 * f - f))
            }
        }
        var targets = calibrationTargets
        while !fields.isEmpty {
            // Far enough from the last ring that the swing over to it is clear, and from the
            // middle when that comes next.
            let last = targets.last!, middleNext = fields.count % 8 == 1
            let far = fields.indices.filter {
                distance(fields[$0], last) > minDistance && (!middleNext || distance(fields[$0], (0, 0)) > minDistance)
            }
            guard let i = far.randomElement() else { return nil }
            targets.append(fields.remove(at: i))
            if fields.count % 8 == 0 { targets.append((0, 0)) }
        }
        return targets
    }

    /// How far apart two rings are, as the arm turns: half the height takes about half as much as
    /// half the width.
    static func distance(_ a: Target, _ b: Target) -> Double { hypot(a.x - b.x, (a.y - b.y) / 2) }
    static let minDistance = 0.3

    let targets: [Target]
    let url: URL
    private(set) var index = 0
    private var held: [Quat] = []
    private var moved = false
    private var window: [(time: Double, attitude: Quat)] = []
    private var stepStart: Double?
    /// Nothing is taken until you say that you are pointing at the first ring.
    private(set) var started = false
    /// While paused you can rest your arm.
    private(set) var paused = false
    private let handle: FileHandle

    /// - Parameters: beam, screen: kept in the file, to work out the misses again later.
    init(targets: [Target], beam: BeamCalibration? = nil, screen: CGSize = .zero) throws {
        self.targets = targets
        try FileManager.default.createDirectory(at: GestureRecorder.folder, withIntermediateDirectories: true)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        url = GestureRecorder.folder.appendingPathComponent("accuracy-\(stamp.string(from: Date())).csv")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
        write("# PointerPods accuracy test, \(Date()); tx,ty = the ring, -1…1; taken = the sample that completed it")
        write(String(format: "# screen %.0f x %.0f", screen.width, screen.height))
        if let beam, let json = try? JSONEncoder().encode(beam) { write("# calibration " + String(decoding: json, as: UTF8.self)) }
        write("uptime,index,tx,ty,speed,qx,qy,qz,qw,gx,gy,gz,loc,taken")
    }

    deinit { try? handle.close() }

    var target: (x: Double, y: Double) { targets[min(index, targets.count - 1)] }

    func start() { started = true }

    func togglePause() {
        paused.toggle()
        window = []
        stepStart = nil
    }

    func feed(_ s: MotionSample) -> Event {
        guard index < targets.count else { return .finished }
        guard started, !paused else { return .waiting }
        if let last = held.last, !moved { moved = (s.attitude * last.conjugate).rotationVector.length > Self.minTurn }
        let start = stepStart ?? s.time
        stepStart = start
        if moved || held.isEmpty, s.speed < CalibrationSession.stillSpeed { window.append((s.time, s.attitude)) } else { window = [] }
        let hold = CalibrationSession.holdTime
        let progress = window.first.map { min((s.time - $0.time) / hold, (s.time - start) / CalibrationSession.minStepTime) } ?? 0
        let taken = progress >= 1
        let q = s.attitude, g = s.currentGravity
        write(String(format: "%.4f,%d,%.4f,%.4f,%.3f,%.6f,%.6f,%.6f,%.6f,%.4f,%.4f,%.4f,%d,%d", s.time, index, target.x, target.y,
                     s.speed, q.x, q.y, q.z, q.w, g.x, g.y, g.z, s.sensorLocation, taken ? 1 : 0))
        guard taken else { return .holding(progress) }
        held.append(Quat.average(window.filter { s.time - $0.time <= hold }.map(\.attitude)))
        window = []
        moved = false
        stepStart = nil
        index += 1
        return index < targets.count ? .next : .finished
    }

    /// How far off the rings the dot would have been, as a share of the screen's width and height.
    func misses(with beam: BeamCalibration) -> [(x: Double, y: Double)] {
        guard let middle = held.first else { return [] }
        return zip(held, targets).dropFirst().map { q, t in
            let p = beam.position(attitude: q, reference: middle)
            return ((min(max(p.x, -1), 1) - t.x) / 2, (min(max(p.y, -1), 1) - t.y) / 2)
        }
    }

    private func write(_ line: String) { handle.write((line + "\n").data(using: .utf8)!) }
}
