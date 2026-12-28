import CoreBluetooth
import Foundation
import IOBluetooth

/// The AirPods setting "Automatic Ear Detection". While it is on, an AirPod stops sending motion
/// as soon as it leaves the ear, so pointing by hand needs it off.
///
/// Apple has no public API for it. macOS's own Bluetooth class has the switch, so it is used where
/// it exists, and always read back: if it didn't take, the setup shows how to do it by hand.
@MainActor
enum EarDetection {
    /// What System Settings calls it, in the Mac's language.
    static let name: String = {
        let key = "Automatic Ear Detection"
        return Bundle(path: "/System/Library/ExtensionKit/Extensions/HeadphoneSettingsExtension.appex")?
            .localizedString(forKey: key, value: key, table: nil) ?? key
    }()

    /// nil if it can't be read: no permission yet, no AirPods connected, or macOS changed.
    static var isOn: Bool? {
        guard CBManager.authorization == .allowedAlways, let device else { return nil }
        return (device.value(forKey: "inEarDetect") as? NSNumber)?.boolValue
    }

    /// Asks for Bluetooth access if needed, switches, and tells whether it took.
    static func set(_ on: Bool) async -> Bool {
        guard await BluetoothAccess.request(), let device else { return false }
        device.setValue(on, forKey: "inEarDetect")
        try? await Task.sleep(for: .seconds(1))
        let took = isOn == on
        Log.write("ear detection \(on ? "on" : "off"): \(took ? "done" : "macOS did not switch it")")
        return took
    }

    private static var device: IOBluetoothDevice? {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        return paired.first { d in
            d.isConnected()
                && ["isInEarDetectionSupported", "inEarDetect", "setInEarDetect:"].allSatisfy { d.responds(to: NSSelectorFromString($0)) }
                && (d.value(forKey: "isInEarDetectionSupported") as? NSNumber)?.boolValue == true
        }
    }
}

/// Shows macOS's Bluetooth question once and waits for the answer.
@MainActor
private final class BluetoothAccess: NSObject, CBCentralManagerDelegate {
    private var manager: CBCentralManager?
    private var answer: CheckedContinuation<Void, Never>?

    static func request() async -> Bool {
        if CBManager.authorization == .notDetermined {
            let access = BluetoothAccess()
            await withCheckedContinuation { c in
                access.answer = c
                access.manager = CBCentralManager(delegate: access, queue: .main)
            }
        }
        return CBManager.authorization == .allowedAlways
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            guard CBManager.authorization != .notDetermined else { return }
            answer?.resume()
            answer = nil
        }
    }
}
