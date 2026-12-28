import AppKit
import PointerCore

/// Records labelled gesture data with on-screen prompts, to tune the gesture detector.
/// Nothing happens to the slides while recording; the overlay only shows what was recognised.
/// Each run writes a new file to ~/Library/Application Support/PointerPods/gesture-recordings/.
@MainActor
final class GestureRecorder {
    /// One screen of the recording.
    struct Step {
        enum Phase: String { case intro, countdown, now, rest }
        /// Machine label in the file (the gesture being asked for).
        let label: String
        let phase: Phase
        let text: String
        let duration: TimeInterval
    }

    /// Shows a line of text on screen.
    var onShow: ((String) -> Void)?
    /// Called once at the end (or when stopped).
    var onFinish: (() -> Void)?

    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PointerPods/gesture-recordings", isDirectory: true)

    let url: URL
    let part: Int
    /// Motion samples written so far.
    private(set) var samples = 0

    static let parts = [(1, "Taps and Flicks"), (2, "Other Movements"), (3, "Talking, 3 Minutes")]
    private let steps: [Step]
    private var handle: FileHandle?
    private var timer: Timer?
    private var index = 0
    private var stepStart: TimeInterval = 0
    private var lastShown = ""

    /// Part 1 records the gestures. Parts 2 and 3 record movements that must not trigger anything:
    /// single ones on request, and a long stretch of ordinary talking.
    init(part: Int) throws {
        self.part = part
        let dir = Self.folder
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        url = dir.appendingPathComponent("gestures-part\(part)-\(stamp.string(from: Date())).csv")

        func block(_ label: String, _ what: String, _ count: Int) -> [Step] {
            var out = [Step(label: label, phase: .intro,
                            text: "Next: \(what), \(count) times. Wait for NOW each time.", duration: 5)]
            for i in 1...count {
                for n in [3, 2, 1] {
                    out.append(Step(label: label, phase: .countdown, text: "\(what) in \(n)…", duration: 1))
                }
                out.append(Step(label: label, phase: .now, text: "NOW: \(what)   (\(i) of \(count))", duration: 3))
                out.append(Step(label: label, phase: .rest, text: "Rest", duration: 2))
            }
            return out
        }
        func free(_ label: String, _ what: String, _ seconds: Int) -> [Step] {
            [Step(label: label, phase: .intro, text: "Next: \(what), for \(seconds) seconds.", duration: 5)]
                + [3, 2, 1].map { Step(label: label, phase: .countdown, text: "Starting in \($0)…", duration: 1) }
                + [Step(label: label, phase: .now, text: "NOW: \(what)", duration: TimeInterval(seconds)),
                   Step(label: label, phase: .rest, text: "Rest", duration: 2)]
        }

        let body: [Step]
        if part == 1 {
            body = free("pointing", "point around at the slide normally", 10)
                + block("double_tap", "double-tap the AirPod", 5)
                + block("flick_right", "flick your wrist to the RIGHT and back", 5)
                + block("flick_left", "flick your wrist to the LEFT and back", 5)
        } else if part == 2 {
            body = block("single_tap", "tap the AirPod ONCE", 3)
                + block("fast_point", "point quickly from one corner to another", 3)
                + block("wrist_roll", "twist your wrist (roll) and back", 3)
                + block("arm_drop", "lower your arm, then raise it and point again", 3)
                + block("regrip", "loosen your grip and grip the AirPod again", 2)
                + free("talking", "talk and gesture naturally while pointing", 15)
        } else {
            body = free("talking", "talk as if you were presenting, without taps or flicks", 180)
        }
        steps = [Step(label: "intro", phase: .intro,
                      text: "Gesture recording, part \(part) of \(Self.parts.count). Just follow the text. ⌃⌥P stops.", duration: 5)]
            + body

        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
        write("# PointerPods gesture recording part \(part), \(Date()), AirPod held in the hand, 50 Hz")
        write("# label = the gesture asked for; phase now = while NOW was on screen")
        write("uptime,label,prompt,phase,ax,ay,az,rx,ry,rz,gx,gy,gz,qx,qy,qz,qw,loc,detected")
    }

    private var step: Step { steps[min(index, steps.count - 1)] }

    func start() {
        index = 0
        stepStart = ProcessInfo.processInfo.systemUptime
        show()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() {
        guard timer != nil else { return }
        timer?.invalidate()
        timer = nil
        try? handle?.close()
        handle = nil
        onFinish?()
    }

    /// Writes one motion sample, labelled with the step on screen.
    func record(_ s: MotionSample, detected: GestureDetector.Gesture?) {
        guard handle != nil else { return }
        samples += 1
        let a = s.accelerationVector, r = s.rotationRateVector, g = s.currentGravity, q = s.attitude
        write(String(format: "%.4f,%@,%d,%@,%.4f,%.4f,%.4f,%.3f,%.3f,%.3f,%.4f,%.4f,%.4f,%.5f,%.5f,%.5f,%.5f,%d,%@",
                     s.time, step.label, index, step.phase.rawValue,
                     a.x, a.y, a.z, r.x, r.y, r.z, g.x, g.y, g.z, q.x, q.y, q.z, q.w,
                     s.sensorLocation, detected.map { "\($0)" } ?? ""))
    }

    private func write(_ line: String) {
        handle?.write((line + "\n").data(using: .utf8)!)
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - stepStart >= step.duration else { return }
        index += 1
        stepStart = now
        if index >= steps.count {
            stop()
            return
        }
        if step.phase == .now { NSSound(named: "Tink")?.play() }
        show()
    }

    private func show() {
        guard step.text != lastShown else { return }
        lastShown = step.text
        onShow?(step.text)
    }
}
