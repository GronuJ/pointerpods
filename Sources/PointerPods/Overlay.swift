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
    private let ring = CAShapeLayer()
    private let messageBox = CALayer()
    private let messageText = CATextLayer()
    private var messageTimer: Timer?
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
            view.layer?.addSublayer(ring)
            view.layer?.addSublayer(dot)
            messageBox.addSublayer(messageText)
            view.layer?.addSublayer(messageBox)
            panel.contentView = view
            self.panel = panel
            styleDot()
            styleRingAndMessage()
        }
        if self.screen != screen {
            panel?.setFrame(screen.frame, display: true)
            messageText.contentsScale = screen.backingScaleFactor
            self.screen = screen
        }
        if panel?.isVisible != true {
            dot.isHidden = true  // until the first position arrives
        }
        panel?.orderFrontRegardless()
    }

    func hide() {
        hideTarget()
        hideMessage()
        panel?.orderOut(nil)
    }

    func hideDot() {
        dot.isHidden = true
    }

    /// A pulsing ring for the calibration targets.
    func showTarget(at point: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.position = point
        ring.isHidden = false
        CATransaction.commit()
        if ring.animation(forKey: "pulse") == nil {
            let pulse = CABasicAnimation(keyPath: "transform.scale")
            pulse.fromValue = 0.75
            pulse.toValue = 1.1
            pulse.duration = 0.6
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            ring.add(pulse, forKey: "pulse")
        }
    }

    func hideTarget() {
        ring.removeAllAnimations()
        ring.isHidden = true
    }

    /// A caption in the lower part of the screen; gone after `duration` if one is given.
    /// Long hints (an error, the ear-detection tip) wrap instead of running off the screen.
    func showMessage(_ text: String, for duration: TimeInterval? = nil) {
        messageTimer?.invalidate()
        let font = NSFont.systemFont(ofSize: 22, weight: .medium)
        let style: [NSAttributedString.Key: Any] = [.font: font]
        let padding = CGSize(width: 28, height: 16)
        let maxWidth = max(320, bounds.width * 0.78)
        let unconstrained = (text as NSString).size(withAttributes: style)
        let textRect = (text as NSString).boundingRect(
            with: NSSize(width: min(ceil(unconstrained.width), maxWidth), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin], attributes: style, context: nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        messageText.string = text
        messageText.font = font
        messageText.fontSize = font.pointSize
        messageText.frame = CGRect(x: padding.width, y: padding.height,
                                   width: ceil(textRect.width) + 2, height: ceil(textRect.height))
        messageBox.bounds = CGRect(x: 0, y: 0, width: ceil(textRect.width) + 2 + 2 * padding.width,
                                   height: ceil(textRect.height) + 2 * padding.height)
        messageBox.position = CGPoint(x: bounds.midX, y: bounds.height * 0.3)
        messageBox.isHidden = false
        CATransaction.commit()
        let fadeIn = CABasicAnimation(keyPath: "opacity")
        fadeIn.fromValue = 0
        fadeIn.toValue = 1
        fadeIn.duration = 0.2
        messageBox.add(fadeIn, forKey: "fadeIn")
        if let duration {
            messageTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.hideMessage() }
            }
        }
    }

    func hideMessage() {
        messageTimer?.invalidate()
        messageTimer = nil
        messageBox.isHidden = true
    }

    private func styleRingAndMessage() {
        let r: CGFloat = 30
        ring.bounds = CGRect(x: 0, y: 0, width: 2 * r, height: 2 * r)
        ring.path = CGPath(ellipseIn: ring.bounds.insetBy(dx: 3, dy: 3), transform: nil)
        ring.fillColor = NSColor.systemRed.withAlphaComponent(0.25).cgColor
        ring.strokeColor = NSColor.white.cgColor
        ring.lineWidth = 5
        ring.shadowColor = NSColor.black.cgColor
        ring.shadowOpacity = 0.6
        ring.shadowRadius = 4
        ring.shadowOffset = .zero
        ring.isHidden = true

        messageBox.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        messageBox.cornerRadius = 18
        messageBox.shadowColor = NSColor.black.cgColor
        messageBox.shadowOpacity = 0.35
        messageBox.shadowRadius = 24
        messageBox.shadowOffset = CGSize(width: 0, height: 6)
        messageBox.isHidden = true
        messageText.foregroundColor = NSColor.white.cgColor
        messageText.alignmentMode = .center
        messageText.isWrapped = true
        messageText.contentsScale = screen?.backingScaleFactor ?? 2
    }

    func move(to point: CGPoint) {
        let appearing = dot.isHidden
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.position = point
        dot.isHidden = false
        CATransaction.commit()
        if appearing {  // a little pop when the dot comes back on screen
            let pop = CABasicAnimation(keyPath: "transform.scale")
            pop.fromValue = 0.4
            pop.toValue = 1
            pop.duration = 0.22
            pop.timingFunction = CAMediaTimingFunction(name: .easeOut)
            dot.add(pop, forKey: "pop")
        } else {
            // Glide to the new position over one motion-sample interval (~20 ms): the 50 Hz
            // steps become one continuous glide, which reads as steadier, for a frame of lag.
            let glide = CABasicAnimation(keyPath: "position")
            glide.fromValue = dot.presentation()?.position ?? point
            glide.toValue = point
            glide.duration = 0.022
            glide.timingFunction = CAMediaTimingFunction(name: .linear)
            dot.add(glide, forKey: "glide")
        }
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
