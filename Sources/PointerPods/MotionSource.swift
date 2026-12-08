import CoreMotion
import Foundation
import PointerCore

/// Head rotation relative to the recentred pose.
struct MotionSample {
    /// Rotation vector in the AirPods' frame at the recentred pose (see `Quat.relative(to:)`).
    var rotation: Vec3
    /// Gravity in the AirPods' frame at the recentred pose, used for the default axes.
    var gravity: Vec3
    /// How fast the AirPod is turning, rad/s.
    var speed: Double
    /// Size of the acceleration without gravity, in g (taps show up here).
    var acceleration: Double = 0
    /// Raw values in the AirPod's frame, for gesture recordings.
    var accelerationVector = Vec3.zero
    var rotationRateVector = Vec3.zero
    var currentGravity = Vec3(0, 0, -1)
    /// 1 = left AirPod, 2 = right AirPod, 0 = unknown.
    var sensorLocation = 0
    /// The CoreMotion attitude now and at the recentred pose (device to world, z up).
    var attitude: Quat
    var referenceAttitude: Quat
    /// Seconds, monotonic.
    var time: TimeInterval
    /// The centre was reset because a different AirPod took over or the connection came back,
    /// so the pointer jumped back to the middle.
    var deviceChanged = false
}

@MainActor
protocol MotionSource: AnyObject {
    var onSample: ((MotionSample) -> Void)? { get set }
    var onStatus: ((String) -> Void)? { get set }
    /// Called with false when the AirPods stop sending motion, true when they start again.
    var onConnectionChange: ((Bool) -> Void)? { get set }
    func start()
    func stop()
    /// The next sample becomes the new centre.
    func recenter()
}

/// Reads AirPods head tracking through Apple's CMHeadphoneMotionManager
/// (AirPods Pro, AirPods Max, AirPods 3 and 4, Beats with head tracking).
@MainActor
final class HeadphoneMotionSource: NSObject, MotionSource, CMHeadphoneMotionManagerDelegate {
    var onSample: ((MotionSample) -> Void)?
    var onStatus: ((String) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?

    private let manager = CMHeadphoneMotionManager()
    private var reference: Quat?
    private var referenceGravity = Vec3(0, 0, -1)
    private var running = false
    /// Which AirPod sends the motion. macOS can switch between left and right.
    private var sensorLocation: CMDeviceMotion.SensorLocation?
    /// The next centre is set because of a device change, not because the user asked.
    private var deviceChangePending = false
    /// When the last motion sample arrived, and a timer that restarts the updates when none come.
    /// CMHeadphoneMotionManager can stay silent after the AirPods drop out or another pair
    /// connects, until the updates are started again (seen when switching to new AirPods).
    private var lastSampleTime = Date.distantPast
    private var watchdog: Timer?
    private var restartsWithoutMotion = 0
    /// CMHeadphoneMotionManager reports "disconnected" and "connected" whenever the updates are
    /// stopped and started, even with no AirPods there. Those aren't real changes, so connection
    /// events are ignored for a moment after a restart, and only changes are passed on.
    private var restartQuietUntil = Date.distantPast
    private var reportedConnected: Bool?

    /// Restart the updates after this long without a sample (s).
    static let silenceLimit: TimeInterval = 5

    func start() {
        guard !running else { return }
        guard manager.isDeviceMotionAvailable else {
            onStatus?("Head tracking is not available on this Mac")
            return
        }
        switch CMHeadphoneMotionManager.authorizationStatus() {
        case .denied, .restricted:
            onStatus?("Motion access denied: allow PointerPods in System Settings › Privacy & Security › Motion & Fitness")
            return
        default:
            break
        }
        running = true
        reference = nil
        manager.delegate = self
        onStatus?("Waiting for AirPods…")
        lastSampleTime = Date()
        restartsWithoutMotion = 0
        restartQuietUntil = Date().addingTimeInterval(1)
        startUpdates()
        watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForSilence() }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        watchdog?.invalidate()
        watchdog = nil
        restartQuietUntil = Date().addingTimeInterval(1)
        manager.stopDeviceMotionUpdates()
    }

    private func startUpdates() {
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
            MainActor.assumeIsolated {
                self?.handle(motion: motion, error: error)
            }
        }
    }

    /// No motion for a while: stop and start the updates, so a newly connected pair is picked up.
    /// AirPods out of the ears send nothing either, so this keeps trying, but only logs the first time.
    private func checkForSilence() {
        guard running, Date().timeIntervalSince(lastSampleTime) >= Self.silenceLimit else { return }
        if restartsWithoutMotion == 0 { Log.write("no AirPods motion for \(Int(Self.silenceLimit)) s: restarting motion updates") }
        restartsWithoutMotion += 1
        lastSampleTime = Date()
        restartQuietUntil = Date().addingTimeInterval(1)
        manager.stopDeviceMotionUpdates()
        startUpdates()
    }

    func recenter() {
        reference = nil
    }

    private func handle(motion: CMDeviceMotion?, error: Error?) {
        if let error {
            onStatus?("AirPods error: \(error.localizedDescription)")
            return
        }
        guard let motion else { return }
        lastSampleTime = Date()
        // Motion is the proof: a connect hidden by a restart's quiet time shows up here.
        if reportedConnected != true { connectionChanged(true) }
        if restartsWithoutMotion > 0 {
            Log.write("AirPods motion back after \(restartsWithoutMotion) restarts")
            restartsWithoutMotion = 0
        }
        // A different AirPod has its own orientation: start again from the middle.
        if let sensorLocation, motion.sensorLocation != sensorLocation {
            Log.write("motion now comes from the \(Self.name(of: motion.sensorLocation)) AirPod: recentering")
            reference = nil
            deviceChangePending = true
        }
        sensorLocation = motion.sensorLocation

        let a = motion.attitude.quaternion
        let q = Quat(x: a.x, y: a.y, z: a.z, w: a.w)
        var deviceChanged = false
        if reference == nil {
            reference = q
            referenceGravity = Vec3(motion.gravity.x, motion.gravity.y, motion.gravity.z)
            deviceChanged = deviceChangePending
            deviceChangePending = false
            onStatus?("Tracking the \(Self.name(of: motion.sensorLocation)) AirPod")
        }
        guard let reference else { return }
        let rate = motion.rotationRate
        let acc = motion.userAcceleration
        onSample?(MotionSample(rotation: q.relative(to: reference),
                               gravity: referenceGravity,
                               speed: Vec3(rate.x, rate.y, rate.z).length,
                               acceleration: Vec3(acc.x, acc.y, acc.z).length,
                               accelerationVector: Vec3(acc.x, acc.y, acc.z),
                               rotationRateVector: Vec3(rate.x, rate.y, rate.z),
                               currentGravity: Vec3(motion.gravity.x, motion.gravity.y, motion.gravity.z),
                               sensorLocation: motion.sensorLocation.rawValue,
                               attitude: q,
                               referenceAttitude: reference,
                               time: motion.timestamp,
                               deviceChanged: deviceChanged))
    }

    private static func name(of location: CMDeviceMotion.SensorLocation) -> String {
        switch location {
        case .headphoneLeft: "left"
        case .headphoneRight: "right"
        default: "connected"
        }
    }

    nonisolated func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.connectionEvent(true) }
        }
    }

    nonisolated func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.connectionEvent(false) }
        }
    }

    private func connectionEvent(_ connected: Bool) {
        guard Date() >= restartQuietUntil, connected != reportedConnected else { return }
        connectionChanged(connected)
    }

    private func connectionChanged(_ connected: Bool) {
        reportedConnected = connected
        if connected {
            Log.write("AirPods motion connected")
            // After a dropout the AirPod may be held differently: start again from the middle.
            if reference != nil {
                reference = nil
                deviceChangePending = true
            }
            onStatus?("AirPods connected")
        } else {
            Log.write("AirPods motion disconnected")
            onStatus?("AirPods disconnected")
        }
        onConnectionChange?(connected)
    }
}

/// Fake head movement for trying the overlay without AirPods (`--simulate`).
@MainActor
final class SimulatedMotionSource: MotionSource {
    var onSample: ((MotionSample) -> Void)?
    var onStatus: ((String) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?

    private var timer: Timer?
    private var offset = Vec3.zero
    private var last = Vec3.zero
    private var lastTime: TimeInterval?

    func start() {
        guard timer == nil else { return }
        onStatus?("Simulated head movement")
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 50, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func recenter() {
        offset = last
    }

    private func tick() {
        let t = ProcessInfo.processInfo.systemUptime
        // A slow figure-of-eight plus a trace of sensor-like jitter. The jitter stays small on
        // purpose: the fused rotation vector the AirPods send is already smooth, and the
        // preview should show what a calibrated pointer really looks like.
        let yaw = 0.25 * sin(t * 0.7) + Double.random(in: -0.0004...0.0004)
        let pitch = 0.14 * sin(t * 1.4) + Double.random(in: -0.0004...0.0004)
        let rotation = Vec3(pitch, 0, yaw)
        let speed = lastTime.map { (rotation - last).length / max(t - $0, 1e-3) } ?? 0
        last = rotation
        lastTime = t
        onSample?(MotionSample(rotation: rotation - offset, gravity: Vec3(0, 0, -1), speed: speed,
                               attitude: Quat(rotationVector: rotation),
                               referenceAttitude: Quat(rotationVector: offset), time: t))
    }
}
