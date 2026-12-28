import AppKit
import QuartzCore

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
final class OverlayController: NSObject {
    private var panel: OverlayPanel?
    private let dot = CALayer()
    /// The calibration target: a hairline track, a progress arc that fills while you hold
    /// still, and a small laser dot in the middle.
    private let target = CALayer()
    private let track = CAShapeLayer()
    private let progressArc = CAShapeLayer()
    private let targetDot = CALayer()
    private let caption = CALayer()
    private let captionText = CATextLayer()
    private var captionTimer: Timer?
    private(set) var screen: NSScreen?

    private var displayLink: CADisplayLink?
    /// Called once per display frame (60–120 Hz) while the overlay is on screen, with the frame's
    /// time on the CACurrentMediaTime clock (the clock motion arrivals are stamped with).
    var onFrame: ((CFTimeInterval) -> Void)?

    /// The drawing area in the panel's own coordinates (origin bottom-left).
    var bounds: CGRect { panel?.contentView?.bounds ?? .zero }

    func show(on screen: NSScreen) {
        if panel == nil {
            let panel = OverlayPanel(frame: screen.frame)
            let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.wantsLayer = true
            [track, progressArc, targetDot].forEach(target.addSublayer)
            caption.addSublayer(captionText)
            [target, dot, caption].forEach { view.layer?.addSublayer($0) }
            panel.contentView = view
            self.panel = panel
            style()
            // Follows the screen the panel is on, at that screen's refresh rate.
            let link = view.displayLink(target: self, selector: #selector(frame(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        displayLink?.isPaused = false
        if self.screen != screen {
            panel?.setFrame(screen.frame, display: true)
            captionText.contentsScale = screen.backingScaleFactor
            self.screen = screen
        }
        if panel?.isVisible != true {
            dot.isHidden = true  // until the first position arrives
        }
        panel?.orderFrontRegardless()
    }

    @objc private func frame(_ link: CADisplayLink) {
        onFrame?(link.timestamp)
    }

    func hide() {
        displayLink?.isPaused = true
        hideTarget()
        hideMessage()
        panel?.orderOut(nil)
    }

    func hideDot() {
        dot.isHidden = true
    }

    // MARK: Dot

    /// Puts the dot at `point` right away. Called every display frame, so no animation is needed.
    func move(to point: CGPoint) {
        let appearing = dot.isHidden
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.position = point
        dot.isHidden = false
        CATransaction.commit()
        if appearing {  // a short grow-in when the dot comes on screen
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 0.3
            grow.toValue = 1
            grow.duration = 0.25
            grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            dot.add(grow, forKey: "grow")
        }
    }

    // MARK: Calibration target

    /// Shows the target at `point`. A new position draws the target in afresh.
    func showTarget(at point: CGPoint) {
        let moved = target.isHidden || target.position != point
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        target.position = point
        target.isHidden = false
        progressArc.strokeEnd = 0
        CATransaction.commit()
        guard moved else { return }
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.5
        grow.toValue = 1
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        let appear = CAAnimationGroup()
        appear.animations = [grow, fade]
        appear.duration = 0.3
        appear.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        target.add(appear, forKey: "appear")
    }

    /// Fills the ring around the target, 0…1.
    func setTargetProgress(_ progress: Double) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.08)
        progressArc.strokeEnd = CGFloat(min(max(progress, 0), 1))
        CATransaction.commit()
    }

    func hideTarget() {
        target.removeAllAnimations()
        target.isHidden = true
    }

    /// The current step was captured: the ring closes and fades out with a short pulse where it
    /// was, while the next target (if any) appears.
    func completeTarget() {
        guard !target.isHidden, let parent = target.superlayer else { return }
        let done = CAShapeLayer()
        done.frame = target.frame
        done.path = progressArc.path
        done.fillColor = nil
        done.strokeColor = Theme.ink.cgColor
        done.lineWidth = Theme.ringWidth
        done.lineCap = .round
        done.shadowColor = NSColor.black.cgColor
        done.shadowOpacity = 0.35
        done.shadowRadius = 3
        done.shadowOffset = .zero
        let center = CALayer()
        let td: CGFloat = 8
        center.frame = CGRect(x: done.bounds.midX - td / 2, y: done.bounds.midY - td / 2, width: td, height: td)
        center.cornerRadius = td / 2
        center.backgroundColor = Theme.laser.cgColor
        done.addSublayer(center)
        parent.addSublayer(done)

        let close = CABasicAnimation(keyPath: "strokeEnd")
        close.fromValue = progressArc.strokeEnd
        close.toValue = 1
        close.duration = 0.12
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 1
        grow.toValue = 1.4
        grow.beginTime = 0.12
        grow.duration = 0.3
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.beginTime = 0.12
        fade.duration = 0.3
        // Hold the start values until the pulse begins (the layer's own opacity is already 0).
        grow.fillMode = .backwards
        fade.fillMode = .backwards
        let group = CAAnimationGroup()
        group.animations = [close, grow, fade]
        group.duration = 0.42
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { done.removeFromSuperlayer() }
        done.opacity = 0
        done.add(group, forKey: "complete")
        CATransaction.commit()
        hideTarget()
    }

    // MARK: Captions

    /// A caption capsule in the lower part of the screen; gone after `duration` if one is given.
    /// `lead` is shown first in a quieter colour, such as a step counter ("2 / 5").
    func showMessage(_ text: String, lead: String? = nil, for duration: TimeInterval? = nil) {
        captionTimer?.invalidate()
        let font = Theme.captionFont()
        let string = NSMutableAttributedString()
        if let lead {
            string.append(NSAttributedString(string: lead + "   ", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .semibold),
                .foregroundColor: Theme.muted,
            ]))
        }
        string.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: Theme.ink]))
        let padding = CGSize(width: 26, height: 13)
        let maxWidth = max(320, bounds.width * 0.7)
        let textRect = string.boundingRect(with: NSSize(width: maxWidth, height: .greatestFiniteMagnitude),
                                           options: [.usesLineFragmentOrigin])
        let textSize = CGSize(width: ceil(textRect.width) + 2, height: ceil(textRect.height))
        let boxHeight = textSize.height + 2 * padding.height
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        captionText.string = string
        captionText.frame = CGRect(origin: CGPoint(x: padding.width, y: padding.height), size: textSize)
        caption.bounds = CGRect(x: 0, y: 0, width: textSize.width + 2 * padding.width, height: boxHeight)
        // A capsule for one line, a rounded card when it wraps.
        caption.cornerRadius = min(boxHeight / 2, 22)
        caption.position = CGPoint(x: bounds.midX, y: bounds.height * 0.24)
        caption.isHidden = false
        caption.opacity = 1
        CATransaction.commit()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.2
        caption.add(fade, forKey: "fade")
        if let duration {
            captionTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.fadeOutMessage() }
            }
        }
    }

    func hideMessage() {
        captionTimer?.invalidate()
        captionTimer = nil
        caption.removeAllAnimations()
        caption.isHidden = true
    }

    private func fadeOutMessage() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.3)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                if self?.caption.opacity == 0 { self?.caption.isHidden = true }
            }
        }
        caption.opacity = 0
        CATransaction.commit()
    }

    // MARK: Style

    private func style() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // The laser dot: a blue core with a soft glow and a faint rim, so it reads on blue slides too.
        let d = Theme.dotDiameter
        dot.bounds = CGRect(x: 0, y: 0, width: d, height: d)
        dot.cornerRadius = d / 2
        dot.backgroundColor = Theme.laser.cgColor
        dot.borderColor = NSColor.white.withAlphaComponent(0.45).cgColor
        dot.borderWidth = 1
        dot.shadowColor = Theme.laser.cgColor
        dot.shadowOpacity = 0.9
        dot.shadowRadius = 10
        dot.shadowOffset = .zero

        // The calibration target.
        let r = Theme.targetRadius
        let box = CGRect(x: 0, y: 0, width: 2 * r, height: 2 * r)
        target.bounds = box
        target.isHidden = true
        let circle = CGMutablePath()
        // Starts at the top and runs clockwise, like a clock hand.
        circle.addArc(center: CGPoint(x: r, y: r), radius: r - Theme.ringWidth / 2,
                      startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)
        for layer in [track, progressArc] {
            layer.frame = box
            layer.path = circle
            layer.fillColor = nil
            layer.lineWidth = Theme.ringWidth
            layer.lineCap = .round
            layer.shadowColor = NSColor.black.cgColor
            layer.shadowOpacity = 0.35
            layer.shadowRadius = 3
            layer.shadowOffset = .zero
        }
        track.strokeColor = Theme.hairline.cgColor
        progressArc.strokeColor = Theme.ink.cgColor
        progressArc.strokeEnd = 0
        let td: CGFloat = 8
        targetDot.frame = CGRect(x: r - td / 2, y: r - td / 2, width: td, height: td)
        targetDot.cornerRadius = td / 2
        targetDot.backgroundColor = Theme.laser.cgColor

        // Captions: a graphite capsule with a hairline edge.
        caption.backgroundColor = Theme.graphite.withAlphaComponent(0.86).cgColor
        caption.borderColor = NSColor.white.withAlphaComponent(0.08).cgColor
        caption.borderWidth = 1
        caption.shadowColor = NSColor.black.cgColor
        caption.shadowOpacity = 0.3
        caption.shadowRadius = 20
        caption.shadowOffset = CGSize(width: 0, height: -4)
        caption.isHidden = true
        captionText.alignmentMode = .center
        captionText.isWrapped = true
        captionText.contentsScale = screen?.backingScaleFactor ?? 2

        CATransaction.commit()
    }
}
