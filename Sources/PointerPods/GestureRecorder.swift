import AppKit
import PointerCore

/// Records labelled gesture data with on-screen prompts, to tune the gesture detector.
/// Nothing happens to the slides while recording; the overlay only shows what was recognised.
/// Each run writes a new file to ~/Library/Application Support/PointerPods/gesture-recordings/.
@MainActor
final class GestureRecorder {
    struct Prompt {
        /// Machine label in the file.
        let label: String
        /// What the user is asked to do.
        let text: String
        let duration: TimeInterval
    }

    /// Shows a line of text on screen.
    var onShow: ((String) -> Void)?
    /// Called once at the end (or when stopped) with the saved file.
    var onFinish: ((URL) -> Void)?

    let url: URL
    private let prompts: [Prompt]
    private static let prepTime: TimeInterval = 1.5
    private var handle: FileHandle?
    private var timer: Timer?
    private var index = 0
    private var phaseStart: TimeInterval = 0
    private var inPrep = true
    private var lastSeen: (text: String, until: TimeInterval)?

    init() throws {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PointerPods/gesture-recordings", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        url = dir.appendingPathComponent("gestures-\(stamp.string(from: Date())).csv")

        func repeated(_ label: String, _ text: String, _ count: Int) -> [Prompt] {
            Array(repeating: Prompt(label: label, text: text, duration: 3), count: count)
        }
        let shuffled = (repeated("double_tap", "Double-tap the AirPod", 8)
            + repeated("flick_right", "Flick your wrist to the RIGHT and back", 8)
            + repeated("flick_left", "Flick your wrist to the LEFT and back", 8)
            + repeated("single_tap", "Tap the AirPod ONCE", 4)
            + repeated("fast_point", "Point quickly from one corner to another", 4)
            + repeated("regrip", "Let go of the AirPod a little and grip it again", 3)
            + repeated("arm_drop", "Lower your arm, then raise it and point again", 3)
            + repeated("wrist_roll", "Twist your wrist (roll) and back", 3)).shuffled()
        prompts = [Prompt(label: "pointing", text: "Point around at the slide normally, like during a talk", duration: 20)]
            + shuffled
            + [Prompt(label: "talking", text: "Talk and gesture naturally while pointing at things", duration: 20)]

        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
        write("# PointerPods gesture recording, \(Date()), AirPod held in the hand, 50 Hz")
        write("# prep = get-ready time before a prompt; labels name the prompt being shown")
        write("uptime,label,prompt,phase,ax,ay,az,rx,ry,rz,gx,gy,gz,qx,qy,qz,qw,loc,detected")
    }

    var currentLabel: String { prompts[min(index, prompts.count - 1)].label }

    func start() {
        index = 0
        beginPrep()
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
        onFinish?(url)
    }

    /// Writes one motion sample, labelled with the prompt on screen.
    func record(_ s: MotionSample, detected: GestureDetector.Gesture?) {
        guard handle != nil else { return }
        let a = s.accelerationVector, r = s.rotationRateVector, g = s.currentGravity, q = s.attitude
        let detectedText = detected.map { "\($0)" } ?? ""
        write(String(format: "%.4f,%@,%d,%@,%.4f,%.4f,%.4f,%.3f,%.3f,%.3f,%.4f,%.4f,%.4f,%.5f,%.5f,%.5f,%.5f,%d,%@",
                     s.time, currentLabel, index, inPrep ? "prep" : "now",
                     a.x, a.y, a.z, r.x, r.y, r.z, g.x, g.y, g.z, q.x, q.y, q.z, q.w,
                     s.sensorLocation, detectedText))
        if let detected {
            let name: String
            switch detected {
            case .tap: name = "tap"
            case .doubleTap: name = "DOUBLE TAP"
            case .flick: name = "FLICK"
            }
            lastSeen = ("seen: \(name)", ProcessInfo.processInfo.systemUptime + 1.2)
            refresh()
        }
    }

    private func write(_ line: String) {
        handle?.write((line + "\n").data(using: .utf8)!)
    }

    private func beginPrep() {
        inPrep = true
        phaseStart = ProcessInfo.processInfo.systemUptime
        refresh()
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - phaseStart
        if inPrep {
            if elapsed >= Self.prepTime {
                inPrep = false
                phaseStart = now
                NSSound(named: "Tink")?.play()
                refresh()
            }
        } else if elapsed >= prompts[index].duration {
            index += 1
            if index >= prompts.count {
                onShow?("Recording done, thank you!")
                stop()
                return
            }
            beginPrep()
        } else if let lastSeen, now > lastSeen.until {
            self.lastSeen = nil
            refresh()
        }
    }

    private func refresh() {
        let prompt = prompts[index]
        let head = "\(index + 1)/\(prompts.count)  "
        var text = inPrep ? head + "Get ready: \(prompt.text.lowercased())…"
                          : head + "NOW: \(prompt.text)"
        if !inPrep, prompt.duration > 5 { text += "  (\(Int(prompt.duration)) s)" }
        if let lastSeen { text += "   ·   \(lastSeen.text)" }
        text += "   ·   ⌃⌥P stops"
        onShow?(text)
    }
}
