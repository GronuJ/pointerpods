import AppKit

/// The AirPods setting "Automatic Ear Detection". While it is on, an AirPod stops sending motion
/// as soon as it leaves the ear, so pointing by hand needs it off.
///
/// Only Apple's own programs may change it. `IOBluetoothDevice.setInEarDetect` exists, but it only
/// changes the Mac's copy: it reads back as off while the AirPods carry on as before.
@MainActor
enum EarDetection {
    /// What System Settings calls it and the page it is on, in the Mac's language.
    static let name = systemText("ExtensionKit/Extensions/HeadphoneSettingsExtension.appex", nil, "Automatic Ear Detection", "Automatic Ear Detection")
    static let page = systemText("PrivateFrameworks/HeadphoneAssets.framework", "HeadphoneSettings-MacOS-Localizable", "AUDIO_ROUTING", "Audio & Routing")

    private static func systemText(_ bundle: String, _ table: String?, _ key: String, _ english: String) -> String {
        Bundle(path: "/System/Library/" + bundle)?.localizedString(forKey: key, value: english, table: table) ?? english
    }

    /// Opens the page of the connected AirPods in System Settings.
    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.HeadphoneSettings") { NSWorkspace.shared.open(url) }
    }
}
