// Generates the 1024×1024 master PNG for the PointerPods app icon:
// a laser dot with a glow, tracked by two rings, on a deep indigo gradient.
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

let rect = CGRect(x: 0, y: 0, width: size, height: size)
let mask = NSBezierPath(roundedRect: rect, xRadius: 224, yRadius: 224)
mask.addClip()
let gradient = NSGradient(starting: NSColor(srgbRed: 0.17, green: 0.21, blue: 0.37, alpha: 1),
                          ending: NSColor(srgbRed: 0.04, green: 0.05, blue: 0.11, alpha: 1))
gradient?.draw(in: mask, angle: -70)

// The laser dot: a red core with a soft glow.
let center = CGFloat(size) / 2
let dotRect = CGRect(x: center - 100, y: center - 100, width: 200, height: 200)
let glow = NSShadow()
glow.shadowColor = NSColor(srgbRed: 1.0, green: 0.17, blue: 0.13, alpha: 0.9)
glow.shadowBlurRadius = 120
glow.shadowOffset = .zero
glow.set()
NSColor(srgbRed: 1.0, green: 0.14, blue: 0.12, alpha: 1).setFill()
NSBezierPath(ovalIn: dotRect).fill()
NSBezierPath(ovalIn: dotRect).fill()   // twice: strengthens the glow
NSShadow().set()

// Two rings: the dot is tracked.
NSColor.white.withAlphaComponent(0.30).setStroke()
var ring = NSBezierPath(ovalIn: CGRect(x: center - 252, y: center - 252, width: 504, height: 504))
ring.lineWidth = 16
ring.stroke()
NSColor.white.withAlphaComponent(0.13).setStroke()
ring = NSBezierPath(ovalIn: CGRect(x: center - 324, y: center - 324, width: 648, height: 648))
ring.lineWidth = 13
ring.stroke()

// A small white highlight for depth.
NSColor.white.withAlphaComponent(0.85).setFill()
NSBezierPath(ovalIn: CGRect(x: center - 52, y: center + 42, width: 36, height: 36)).fill()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("no png") }
let out = URL(fileURLWithPath: "Resources/AppIcon.iconset/icon_512x512@2x.png")
try! FileManager.default.createDirectory(at: out.deletingLastPathComponent(),
                                         withIntermediateDirectories: true)
try! png.write(to: out)
print("wrote \(out.path)")
