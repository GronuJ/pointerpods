import AppKit

/// The "Welcome & Quick Start" window. Shown on the first launch, and again from the menu
/// (or at every launch, if chosen). Built in code so the whole app stays storyboard-free.
@MainActor
final class WelcomeController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var welcomeAtLaunch: NSButton?
    private let prefs = Preferences()

    func showWelcome() {
        if window == nil { window = buildWindow() }
        guard let window else { return }
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func buildWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Welcome to PointerPods"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self

        let background = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 560, height: 480))
        background.material = .underWindowBackground
        background.blendingMode = .behindWindow
        background.state = .active

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)

        let header = NSStackView(views: [iconView(), titleStack()])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 16
        stack.addArrangedSubview(header)

        let steps = NSStackView()
        steps.orientation = .vertical
        steps.alignment = .leading
        steps.spacing = 12
        steps.addArrangedSubview(step(1, title: "Wear your AirPods and start a slideshow.",
                                      detail: "PointerPods finds the PowerPoint slideshow automatically. The dot also floats above Keynote, PDFs — anything on screen."))
        steps.addArrangedSubview(step(2, title: "Press ⌃⌥P to switch the pointer on.",
                                      detail: "A red dot appears in the middle and follows your head. ⌃⌥C recenters it, ⌃⌥P hides it again."))
        steps.addArrangedSubview(step(3, title: "Press ⌃⌥K once to calibrate.",
                                      detail: "Look at each ring and hold still until it ticks. Saved for next time — no setup before every talk."))
        steps.addArrangedSubview(step(4, title: "Squeeze the stem to change slides.",
                                      detail: "Once for the next slide, twice for the previous one. macOS asks once for permission to control PowerPoint."))
        stack.addArrangedSubview(steps)

        stack.addArrangedSubview(label("The first launch asks for Motion & Fitness access — allow it and you're set.",
                                       size: 12, color: .secondaryLabelColor, wrap: 470))
        stack.addArrangedSubview(label("Prefer a laser-pointer feel? Hold one AirPod in your hand and point with it: Point With AirPods › In Your Hand.",
                                       size: 12, color: .secondaryLabelColor, wrap: 470))

        let checkbox = NSButton(checkboxWithTitle: "Show this guide at every launch",
                                target: self, action: #selector(toggleWelcomeAtLaunch(_:)))
        checkbox.controlSize = .small
        checkbox.font = .systemFont(ofSize: 12)
        checkbox.state = prefs.welcomeAtLaunch ? .on : .off
        welcomeAtLaunch = checkbox
        stack.addArrangedSubview(checkbox)

        let buttonsRow = NSStackView()
        buttonsRow.orientation = .horizontal
        buttonsRow.alignment = .centerY
        buttonsRow.spacing = 12
        let guide = NSButton(title: "View the Guide", target: self, action: #selector(openGuide))
        guide.bezelStyle = .rounded
        let start = NSButton(title: "Get Started", target: self, action: #selector(getStarted))
        start.bezelStyle = .rounded
        start.keyEquivalent = "\r"
        buttonsRow.addView(NSView(), in: .leading)
        buttonsRow.addView(guide, in: .trailing)
        buttonsRow.addView(start, in: .trailing)
        stack.addArrangedSubview(buttonsRow)
        buttonsRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: background.topAnchor, constant: 32),
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -32),
        ])
        window.contentView = background
        let height = max(420, stack.fittingSize.height + 64)
        window.setContentSize(NSSize(width: 560, height: height))
        return window
    }

    // MARK: - Pieces

    private func iconView() -> NSView {
        let view = NSImageView(image: NSApp.applicationIconImage)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: 64),
            view.heightAnchor.constraint(equalToConstant: 64),
        ])
        return view
    }

    private func titleStack() -> NSView {
        let stack = NSStackView(views: [
            label("PointerPods", size: 28, weight: .bold, color: .labelColor),
            label("Your AirPods are the laser pointer.", size: 14, color: .secondaryLabelColor),
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        return stack
    }

    private func step(_ number: Int, title: String, detail: String) -> NSView {
        let text = NSStackView(views: [
            label(title, size: 13, weight: .semibold, color: .labelColor),
            label(detail, size: 12, color: .secondaryLabelColor, wrap: 430),
        ])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let row = NSStackView(views: [badge(number), text])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 14
        return row
    }

    private func badge(_ number: Int) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        container.layer?.cornerRadius = 13
        container.translatesAutoresizingMaskIntoConstraints = false
        let text = NSTextField(labelWithString: String(number))
        text.font = .systemFont(ofSize: 13, weight: .bold)
        text.textColor = .white
        text.alignment = .center
        text.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(text)
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 26),
            container.heightAnchor.constraint(equalToConstant: 26),
            text.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            text.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        return container
    }

    private func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular,
                       color: NSColor, wrap: CGFloat? = nil) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        if let wrap {
            field.preferredMaxLayoutWidth = wrap
            field.maximumNumberOfLines = 0
        }
        return field
    }

    // MARK: - Actions

    @objc private func getStarted() {
        window?.performClose(nil)
    }

    @objc private func openGuide() {
        NSWorkspace.shared.open(Links.guide)
    }

    @objc private func toggleWelcomeAtLaunch(_ sender: NSButton) {
        prefs.welcomeAtLaunch = sender.state == .on
    }

    func windowWillClose(_ notification: Notification) {
        prefs.hasSeenWelcome = true
    }
}
