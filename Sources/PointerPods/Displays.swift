import AppKit
import PointerCore

enum Displays {
    static let powerPointBundleID = "com.microsoft.Powerpoint"

    static func displayID(of screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static func screen(withID id: UInt32) -> NSScreen? {
        NSScreen.screens.first { displayID(of: $0) == id }
    }

    /// The screen showing the PowerPoint slideshow, if one is running.
    /// Uses window bounds only (no window titles), so it needs no Screen Recording permission.
    static func slideshowScreen() -> NSScreen? {
        let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: powerPointBundleID)
            .map(\.processIdentifier))
        guard !pids.isEmpty else { return nil }

        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let bounds: [CGRect] = windows.compactMap { window in
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let dict = window[kCGWindowBounds as String] as! CFDictionary?,
                  let rect = CGRect(dictionaryRepresentation: dict)
            else { return nil }
            return rect
        }

        let displays: [DisplayInfo] = NSScreen.screens.compactMap { screen in
            guard let id = displayID(of: screen) else { return nil }
            return DisplayInfo(id: id, bounds: CGDisplayBounds(id), isBuiltin: CGDisplayIsBuiltin(id) != 0)
        }

        return SlideshowDisplayPicker.pick(displays: displays, windowBounds: bounds).flatMap(screen(withID:))
    }
}
