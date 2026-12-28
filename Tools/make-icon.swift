// Generates the 1024×1024 master PNG for the PointerPods app icon in the "Graphite & Laser"
// style (docs/DESIGN.md): a graphite squircle on the macOS icon grid, and an earbud that
// reads as the letter P, with the laser dot filling the P's eye.
// Run from the repo root:  swift Tools/make-icon.swift
// (Tools/make-icon.sh wraps this and builds the .icns with sips + iconutil.)
import AppKit

let size = 1024
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0) else { fatalError("no bitmap") }
rep.size = NSSize(width: size, height: size)
NSGraphicsContext.saveGraphicsState()
guard let context = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("no context") }
NSGraphicsContext.current = context

// The macOS icon grid: an 824 pt squircle centred in the 1024 canvas, with a soft drop shadow.
let laser = NSColor(srgbRed: 0.243, green: 0.608, blue: 1.0, alpha: 1)   // #3E9BFF
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
let drop = NSShadow()
drop.shadowColor = NSColor.black.withAlphaComponent(0.35)
drop.shadowBlurRadius = 28
drop.shadowOffset = NSSize(width: 0, height: -10)
NSGraphicsContext.saveGraphicsState()
drop.set()
NSColor(srgbRed: 0.071, green: 0.075, blue: 0.086, alpha: 1).setFill()
shape.fill()
NSGraphicsContext.restoreGraphicsState()

// Graphite, a touch lighter at the top.
NSGraphicsContext.saveGraphicsState()
shape.addClip()
NSGradient(starting: NSColor(srgbRed: 0.165, green: 0.172, blue: 0.192, alpha: 1),   // #2A2C31
           ending: NSColor(srgbRed: 0.063, green: 0.067, blue: 0.078, alpha: 1))?     // #101114
    .draw(in: shape, angle: -90)

// The P: a round head and a stem, the shape of an earbud. AppKit's y points up. The P stands a
// little right of centre by its outline, because its weight is in the stem on the left.
let head = CGPoint(x: 524, y: 587), radius: CGFloat = 190
let left = head.x - radius, stem: CGFloat = 124
NSColor(srgbRed: 0.957, green: 0.957, blue: 0.961, alpha: 1).setFill()   // #F4F4F5
func circle(_ r: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: CGRect(x: head.x - r, y: head.y - r, width: 2 * r, height: 2 * r))
}
circle(radius).fill()
// Square off the bowl where it meets the stem.
NSBezierPath(rect: CGRect(x: left + stem / 2, y: head.y - radius, width: radius - stem / 2, height: radius)).fill()
NSBezierPath(roundedRect: CGRect(x: left, y: 243, width: stem, height: head.y - 243 + stem / 2),
             xRadius: stem / 2, yRadius: stem / 2).fill()

// The laser dot fills the eye of the P. No glow and no dark gap around it: with those it looked
// like a camera eye.
laser.setFill()
circle(102).fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("no png") }
let out = URL(fileURLWithPath: "Resources/AppIcon.iconset/icon_512x512@2x.png")
try! FileManager.default.createDirectory(at: out.deletingLastPathComponent(),
                                         withIntermediateDirectories: true)
try! png.write(to: out)
print("wrote \(out.path)")
