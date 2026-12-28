import Foundation
import PointerCore

/// Where the AirPod is while pointing.
enum ControlMode: String, CaseIterable {
    /// One AirPod held in the hand, the other in the case. The dot follows how it turns, like a mouse.
    case air
    /// The same, but the dot is where the AirPod points, like a laser pointer.
    case hand
    /// Both AirPods in the ears: point with your head.
    case head

    var isHand: Bool { self != .head }

    var title: String {
        switch self {
        case .head: "Point With Your Head"
        case .hand: "Point With an AirPod in Your Hand"
        case .air: "Air Mouse With an AirPod in Your Hand"
        }
    }
}

/// Settings remembered between launches.
struct Preferences {
    private let defaults = UserDefaults.standard

    var controlMode: ControlMode {
        get {
            // The head was the default before: whoever calibrated it without ever choosing keeps it.
            defaults.string(forKey: "controlMode").flatMap(ControlMode.init(rawValue:)) ?? (headCalibration == nil ? .air : .head)
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "controlMode") }
    }

    var hasSeenSetup: Bool {
        get { defaults.bool(forKey: "hasSeenSetup") }
        nonmutating set { defaults.set(newValue, forKey: "hasSeenSetup") }
    }

    var smoothing: Smoothing {
        get { Smoothing(rawValue: defaults.integer(forKey: "smoothingLevel")) ?? .lightest }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "smoothingLevel") }
    }

    /// A display ID, or nil for "automatic" (the PowerPoint slideshow screen).
    var fixedDisplayID: UInt32? {
        get { (defaults.object(forKey: "fixedDisplayID") as? NSNumber)?.uint32Value }
        nonmutating set {
            if let newValue { defaults.set(NSNumber(value: newValue), forKey: "fixedDisplayID") }
            else { defaults.removeObject(forKey: "fixedDisplayID") }
        }
    }

    /// Saved head calibration, or nil to use the default axes.
    var headCalibration: PointerAxes? {
        get { load("calibration") }
        nonmutating set { save(newValue, "calibration") }
    }

    /// Saved hand calibration (laser-pointer model), or nil if not calibrated yet.
    var handCalibration: BeamCalibration? {
        get { load("calibration.hand.corners") }
        nonmutating set { save(newValue, "calibration.hand.corners") }
    }

    private func load<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func save<T: Encodable>(_ value: T?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
        else { defaults.removeObject(forKey: key) }
    }
}
