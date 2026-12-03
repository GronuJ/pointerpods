import CoreMotion
import Foundation

/// Head orientation relative to the recentred pose.
struct MotionSample {
    /// Radians, positive = turned left.
    var yaw: Double
    /// Radians, positive = tilted up.
    var pitch: Double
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
    private var reference: CMAttitude?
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
        guard let motion, let attitude = motion.attitude.copy() as? CMAttitude else { return }
        if reference == nil {
            reference = attitude.copy() as? CMAttitude
            onStatus?("Tracking your AirPods")
        }
        guard let reference else { return }
        attitude.multiply(byInverseOf: reference)
        onSample?(MotionSample(yaw: attitude.yaw, pitch: attitude.pitch, time: motion.timestamp))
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
    private var offset = (yaw: 0.0, pitch: 0.0)
    private var last = (yaw: 0.0, pitch: 0.0)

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
        // A slow figure-of-eight plus sensor-like jitter.
        let yaw = 0.25 * sin(t * 0.7) + Double.random(in: -0.003...0.003)
        let pitch = 0.14 * sin(t * 1.4) + Double.random(in: -0.003...0.003)
        last = (yaw, pitch)
        onSample?(MotionSample(yaw: yaw - offset.yaw, pitch: pitch - offset.pitch, time: t))
    }
}
