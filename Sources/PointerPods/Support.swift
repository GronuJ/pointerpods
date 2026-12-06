import AppKit
import ServiceManagement

/// Links shown in the menu and the welcome window.
enum Links {
    /// Where users look for new versions ("Check for Updates…" opens this).
    static let releases = URL(string: "https://github.com/GronuJ/pointerpods/releases/latest")!
    /// The README with the full guide.
    static let guide = URL(string: "https://github.com/GronuJ/pointerpods#readme")!
}

/// "Launch at Login" through SMAppService (System Settings › General › Login Items).
enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns an error message, or nil on success. Fails when the app is not in
    /// /Applications or ~/Applications.
    static func set(_ enabled: Bool) -> String? {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            Log.write("launch at login: \(error.localizedDescription)")
            return error.localizedDescription
        }
    }
}
