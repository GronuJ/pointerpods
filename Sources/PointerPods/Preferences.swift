import Foundation
import PointerCore

/// Where the AirPod is while pointing.
enum ControlMode: String, CaseIterable {
    /// Both AirPods in the ears: point with your head.
    case head
    /// One AirPod held in the hand like a laser pointer, the other in the case.
    case hand

    var title: String {
        switch self {
        case .head: "On Your Head"
        case .hand: "In Your Hand"
        }
    }
}

/// Settings remembered between launches.
struct Preferences {
    private let defaults = UserDefaults.standard

    var sensitivity: Sensitivity {
        get { defaults.string(forKey: "sensitivity").flatMap(Sensitivity.init(rawValue:)) ?? .medium }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "sensitivity") }
    }

    var smoothing: Smoothing {
        get { defaults.string(forKey: "smoothing").flatMap(Smoothing.init(rawValue:)) ?? .medium }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "smoothing") }
    }

    var dotSize: DotSize {
        get { defaults.string(forKey: "dotSize").flatMap(DotSize.init(rawValue:)) ?? .medium }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "dotSize") }
    }

    var dotColor: DotColor {
        get { defaults.string(forKey: "dotColor").flatMap(DotColor.init(rawValue:)) ?? .red }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "dotColor") }
    }

    var invertHorizontal: Bool {
        get { defaults.bool(forKey: "invertHorizontal") }
        nonmutating set { defaults.set(newValue, forKey: "invertHorizontal") }
    }

    var invertVertical: Bool {
        get { defaults.bool(forKey: "invertVertical") }
        nonmutating set { defaults.set(newValue, forKey: "invertVertical") }
    }

    /// A display ID, or nil for "automatic" (the PowerPoint slideshow screen).
    var fixedDisplayID: UInt32? {
        get { (defaults.object(forKey: "fixedDisplayID") as? NSNumber)?.uint32Value }
        nonmutating set {
            if let newValue { defaults.set(NSNumber(value: newValue), forKey: "fixedDisplayID") }
            else { defaults.removeObject(forKey: "fixedDisplayID") }
        }
    }

    /// AirPods stem presses change slides while a slideshow runs. On unless switched off.
    var pressChangesSlides: Bool {
        get { defaults.object(forKey: "pressChangesSlides") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "pressChangesSlides") }
    }

    /// In hand mode, double-tapping the AirPod or flicking the wrist changes slides. On unless switched off.
    var gesturesChangeSlides: Bool {
        get { defaults.object(forKey: "gesturesChangeSlides") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "gesturesChangeSlides") }
    }

    /// Flick left for the next slide and right for the previous one, instead of the other way.
    var swapFlicks: Bool {
        get { defaults.bool(forKey: "swapFlicks") }
        nonmutating set { defaults.set(newValue, forKey: "swapFlicks") }
    }

    var controlMode: ControlMode {
        get { defaults.string(forKey: "controlMode").flatMap(ControlMode.init(rawValue:)) ?? .head }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "controlMode") }
    }

    /// The user has closed the welcome window, so it isn't pushed on them again.
    var hasSeenWelcome: Bool {
        get { defaults.bool(forKey: "hasSeenWelcome") }
        nonmutating set { defaults.set(newValue, forKey: "hasSeenWelcome") }
    }

    /// Show the welcome & quick start guide on every launch.
    var welcomeAtLaunch: Bool {
        get { defaults.bool(forKey: "welcomeAtLaunch") }
        nonmutating set { defaults.set(newValue, forKey: "welcomeAtLaunch") }
    }

    /// Show the pointer when a PowerPoint slideshow starts, hide it again when it ends.
    var autoShowWithSlideshow: Bool {
        get { defaults.object(forKey: "autoShowWithSlideshow") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "autoShowWithSlideshow") }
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

    var mapping: MappingSettings {
        MappingSettings(invertHorizontal: invertHorizontal, invertVertical: invertVertical)
    }
}
