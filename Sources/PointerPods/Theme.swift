import AppKit

/// "Graphite & Laser": the one look shared by the app, its icon and the repo (docs/DESIGN.md).
///
/// Graphite surfaces, white text, and a single accent: the laser blue. One motif everywhere:
/// a dot inside a hairline ring.
enum Theme {
    /// The laser. The only accent colour; nothing else is blue.
    static let laser = NSColor(srgbRed: 0.243, green: 0.608, blue: 1.0, alpha: 1)            // #3E9BFF
    /// Surfaces: captions and the icon background.
    static let graphite = NSColor(srgbRed: 0.071, green: 0.075, blue: 0.086, alpha: 1)     // #121316
    static let ink = NSColor.white
    /// Secondary text, such as the step counter.
    static let muted = NSColor(srgbRed: 0.604, green: 0.604, blue: 0.627, alpha: 1)       // #9A9AA0
    /// Hairlines: rings and outlines.
    static let hairline = NSColor.white.withAlphaComponent(0.28)

    static let dotDiameter: CGFloat = 18
    static let targetRadius: CGFloat = 28
    static let ringWidth: CGFloat = 3

    static func captionFont(size: CGFloat = 17) -> NSFont { .systemFont(ofSize: size, weight: .medium) }

    /// The menu-bar icon: a hairline ring, with the laser dot inside while the pointer is on.
    /// A template image, so macOS tints it for light and dark menu bars.
    static func menuBarIcon(active: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            NSColor.black.set()
            let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 2.25, dy: 2.25))
            ring.lineWidth = 1.5
            ring.stroke()
            let d: CGFloat = active ? 7 : 3
            NSBezierPath(ovalIn: CGRect(x: rect.midX - d / 2, y: rect.midY - d / 2, width: d, height: d)).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "PointerPods"
        return image
    }
}
