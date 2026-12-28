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

    /// The middle, the corners, points in between, and the middle again to see the drift.
    static let targets: [(x: Double, y: Double)] = {
        let f = CalibrationSession.targetFraction
        return [(0, 0), (-f, f), (f, f), (f, -f), (-f, -f),
                (0.45, 0), (-0.45, 0.45), (0, -f), (f, 0), (-0.45, -0.45), (0, 0.45), (-f, 0), (0.45, 0.45),
                (0, f), (0.45, -0.45), (-0.45, 0), (0, -0.45), (0, 0)]
    }()

    let url: URL
    private(set) var index = 0
    private var held: [Quat] = []
    private var moved = false
    private var window: [(time: Double, attitude: Quat)] = []
    private var stepStart: Double?
    /// Nothing is taken until you say that you are pointing at the first ring.
    private(set) var started = false
    private let handle: FileHandle

    init() throws {
        try FileManager.default.createDirectory(at: GestureRecorder.folder, withIntermediateDirectories: true)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        url = GestureRecorder.folder.appendingPathComponent("accuracy-\(stamp.string(from: Date())).csv")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
        write("# PointerPods accuracy test, \(Date()); tx,ty = the ring, -1…1; taken = the sample that completed it")
        write("uptime,index,tx,ty,speed,qx,qy,qz,qw,gx,gy,gz,loc,taken")
    }

    deinit { try? handle.close() }

    var target: (x: Double, y: Double) { Self.targets[min(index, Self.targets.count - 1)] }

    func start() { started = true }

    func feed(_ s: MotionSample) -> Event {
        guard index < Self.targets.count else { return .finished }
        guard started else { return .waiting }
        if let last = held.last, !moved { moved = (s.attitude * last.conjugate).rotationVector.length > Self.minTurn }
        let start = stepStart ?? s.time
        stepStart = start
        if moved || held.isEmpty, s.speed < CalibrationSession.stillSpeed { window.append((s.time, s.attitude)) } else { window = [] }
        let hold = CalibrationSession.holdTime
        let progress = window.first.map { min((s.time - $0.time) / hold, (s.time - start) / CalibrationSession.minStepTime) } ?? 0
        let taken = progress >= 1
        let q = s.attitude, g = s.currentGravity
        write(String(format: "%.4f,%d,%.2f,%.2f,%.3f,%.6f,%.6f,%.6f,%.6f,%.4f,%.4f,%.4f,%d,%d", s.time, index, target.x, target.y,
                     s.speed, q.x, q.y, q.z, q.w, g.x, g.y, g.z, s.sensorLocation, taken ? 1 : 0))
        guard taken else { return .holding(progress) }
        held.append(Quat.average(window.filter { s.time - $0.time <= hold }.map(\.attitude)))
        window = []
        moved = false
        stepStart = nil
        index += 1
        return index < Self.targets.count ? .next : .finished
    }

    /// How far off the rings the dot would have been, as a share of the screen's width and height.
    func misses(with beam: BeamCalibration) -> [(x: Double, y: Double)] {
        guard let middle = held.first else { return [] }
        return zip(held, Self.targets).dropFirst().map { q, t in
            let p = beam.position(attitude: q, reference: middle)
            return ((min(max(p.x, -1), 1) - t.x) / 2, (min(max(p.y, -1), 1) - t.y) / 2)
        }
    }

    private func write(_ line: String) { handle.write((line + "\n").data(using: .utf8)!) }
}
