import CoreMotion
import Foundation
import PointerCore

/// Head rotation relative to the recentred pose.
struct MotionSample {
    /// Rotation vector in the AirPods' frame at the recentred pose (see `Quat.relative(to:)`).
    var rotation: Vec3
    /// Gravity in the AirPods' frame at the recentred pose, used for the default axes.
    var gravity: Vec3
    /// How fast the head is turning, rad/s.
    var speed: Double
    /// Seconds, monotonic.
    var time: TimeInterval
}

@MainActor
protocol MotionSource: AnyObject {
    var onSample: ((MotionSample) -> Void)? { get set }
    var onStatus: ((String) -> Void)? { get set }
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

    private let manager = CMHeadphoneMotionManager()
    private var reference: Quat?
    private var referenceGravity = Vec3(0, 0, -1)
    private var running = false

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
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
            MainActor.assumeIsolated {
                self?.handle(motion: motion, error: error)
            }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        manager.stopDeviceMotionUpdates()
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
        let a = motion.attitude.quaternion
        let q = Quat(x: a.x, y: a.y, z: a.z, w: a.w)
        if reference == nil {
            reference = q
            referenceGravity = Vec3(motion.gravity.x, motion.gravity.y, motion.gravity.z)
            onStatus?("Tracking your AirPods")
        }
        guard let reference else { return }
        let rate = motion.rotationRate
        onSample?(MotionSample(rotation: q.relative(to: reference),
                               gravity: referenceGravity,
                               speed: Vec3(rate.x, rate.y, rate.z).length,
                               time: motion.timestamp))
    }

    nonisolated func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onStatus?("AirPods connected") }
        }
    }

    nonisolated func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onStatus?("AirPods disconnected") }
        }
    }
}

/// Fake head movement for trying the overlay without AirPods (`--simulate`).
@MainActor
final class SimulatedMotionSource: MotionSource {
    var onSample: ((MotionSample) -> Void)?
    var onStatus: ((String) -> Void)?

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
        // A slow figure-of-eight plus sensor-like jitter: yaw around z (up), pitch around x.
        let yaw = 0.25 * sin(t * 0.7) + Double.random(in: -0.003...0.003)
        let pitch = 0.14 * sin(t * 1.4) + Double.random(in: -0.003...0.003)
        let rotation = Vec3(pitch, 0, yaw)
        let speed = lastTime.map { (rotation - last).length / max(t - $0, 1e-3) } ?? 0
        last = rotation
        lastTime = t
        onSample?(MotionSample(rotation: rotation - offset, gravity: Vec3(0, 0, -1), speed: speed, time: t))
    }
}
