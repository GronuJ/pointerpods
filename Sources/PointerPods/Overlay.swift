import AppKit
import QuartzCore

enum DotSize: String, CaseIterable {
    case small, medium, large

    var title: String { rawValue.capitalized }

    var diameter: CGFloat {
        switch self {
        case .small: 14
        case .medium: 22
        case .large: 34
        }
    }
}

enum DotColor: String, CaseIterable {
    case red, green, blue

    var title: String { rawValue.capitalized }

    var color: NSColor {
        switch self {
        case .red: NSColor(srgbRed: 1.0, green: 0.12, blue: 0.1, alpha: 1)
        case .green: NSColor(srgbRed: 0.15, green: 1.0, blue: 0.3, alpha: 1)
        case .blue: NSColor(srgbRed: 0.2, green: 0.55, blue: 1.0, alpha: 1)
        }
    }
}

/// A transparent, click-through window above everything (including PowerPoint's slideshow)
/// that draws the laser dot. It never takes focus, so keyboard and clicker keep going to PowerPoint.
private final class OverlayPanel: NSPanel {
    init(frame: NSRect) {
        super.init(contentRect: frame,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        sharingType = .readOnly
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class OverlayController {
    private var panel: OverlayPanel?
    private let dot = CALayer()
    private(set) var screen: NSScreen?

    var size: DotSize = .medium { didSet { styleDot() } }
    var color: DotColor = .red { didSet { styleDot() } }

    /// The drawing area in the panel's own coordinates (origin bottom-left).
    var bounds: CGRect { panel?.contentView?.bounds ?? .zero }

    func show(on screen: NSScreen) {
        if panel == nil {
            let panel = OverlayPanel(frame: screen.frame)
            let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.wantsLayer = true
            view.layer?.addSublayer(dot)
            panel.contentView = view
            self.panel = panel
            styleDot()
        }
        if self.screen != screen {
            panel?.setFrame(screen.frame, display: true)
            self.screen = screen
        }
        dot.isHidden = true  // until the first position arrives
        panel?.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func move(to point: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.position = point
        dot.isHidden = false
        CATransaction.commit()
    }

    private func styleDot() {
        let d = size.diameter
        let c = color.color.cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.bounds = CGRect(x: 0, y: 0, width: d, height: d)
        dot.cornerRadius = d / 2
        dot.backgroundColor = c
        dot.borderColor = NSColor.white.withAlphaComponent(0.55).cgColor
        dot.borderWidth = max(1, d / 14)
        dot.shadowColor = c
        dot.shadowOpacity = 0.9
        dot.shadowRadius = d * 0.6
        dot.shadowOffset = .zero
        CATransaction.commit()
    }
}
