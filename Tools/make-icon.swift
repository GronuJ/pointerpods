// Generates the 1024×1024 master PNG for the PointerPods app icon in the "Graphite & Laser"
// style (docs/DESIGN.md): a graphite squircle on the macOS icon grid, one hairline ring, and
// the laser dot in the middle.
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
let laser = NSColor(srgbRed: 1.0, green: 0.231, blue: 0.188, alpha: 1)   // #FF3B30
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

let center = CGFloat(size) / 2

// The hairline ring.
NSColor.white.withAlphaComponent(0.2).setStroke()
let ring = NSBezierPath(ovalIn: CGRect(x: center - 262, y: center - 262, width: 524, height: 524))
ring.lineWidth = 12
ring.stroke()

// A white arc on the ring: the progress arc the calibration target fills while you hold still.
let arc = NSBezierPath()
arc.appendArc(withCenter: CGPoint(x: center, y: center), radius: 262, startAngle: 90, endAngle: -30, clockwise: true)
arc.lineWidth = 12
arc.lineCapStyle = .round
NSColor.white.withAlphaComponent(0.92).setStroke()
arc.stroke()

// The laser dot with its glow.
let dot = NSBezierPath(ovalIn: CGRect(x: center - 84, y: center - 84, width: 168, height: 168))
let glow = NSShadow()
glow.shadowColor = laser.withAlphaComponent(0.85)
glow.shadowBlurRadius = 110
glow.shadowOffset = .zero
NSGraphicsContext.saveGraphicsState()
glow.set()
laser.setFill()
dot.fill()
dot.fill()  // twice: a fuller glow
NSGraphicsContext.restoreGraphicsState()
NSColor.white.withAlphaComponent(0.35).setStroke()
dot.lineWidth = 6
dot.stroke()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("no png") }
let out = URL(fileURLWithPath: "Resources/AppIcon.iconset/icon_512x512@2x.png")
try! FileManager.default.createDirectory(at: out.deletingLastPathComponent(),
                                         withIntermediateDirectories: true)
try! png.write(to: out)
print("wrote \(out.path)")
