import CoreGraphics

public struct DisplayInfo: Equatable, Sendable {
    public let id: UInt32
    /// Global Quartz coordinates (origin top-left of the main display), as from `CGDisplayBounds`.
    public let bounds: CGRect
    public let isBuiltin: Bool

    public init(id: UInt32, bounds: CGRect, isBuiltin: Bool) {
        self.id = id
        self.bounds = bounds
        self.isBuiltin = isBuiltin
    }
}

/// Finds the display that shows the PowerPoint slideshow.
public enum SlideshowDisplayPicker {
    /// - Parameters:
    ///   - displays: all connected displays.
    ///   - windowBounds: on-screen PowerPoint windows, in the same Quartz coordinates.
    /// - Returns: a display completely covered by a PowerPoint window (a slideshow or a
    ///   full-screen window), or nil if there is none. With Presenter View both screens are
    ///   covered; the slides normally go to the external display, so that one wins.
    public static func pick(displays: [DisplayInfo], windowBounds: [CGRect]) -> UInt32? {
        let covered = displays.filter { display in
            windowBounds.contains { $0.insetBy(dx: -2, dy: -2).contains(display.bounds) }
        }
        return (covered.first { !$0.isBuiltin } ?? covered.first)?.id
    }
}
