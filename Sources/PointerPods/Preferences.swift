import Foundation
import PointerCore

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

    var mapping: MappingSettings {
        MappingSettings(sensitivity: sensitivity, invertHorizontal: invertHorizontal, invertVertical: invertVertical)
    }
}
