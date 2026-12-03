import AppKit
import Carbon.HIToolbox
import PointerCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let prefs = Preferences()
    private let overlay = OverlayController()
    private let hotKeys = HotKeys()
    private let simulate = CommandLine.arguments.contains("--simulate")

    private var source: MotionSource!
    private var statusItem: NSStatusItem!
    private var filterX = Smoothing.medium.makeFilter()
    private var filterY = Smoothing.medium.makeFilter()
    private var screenCheckTimer: Timer?
    private var visible = false
    private var statusText = "Pointer off"
    private var calibratedAxes: PointerAxes?
    private let slides = PowerPointSlides()
    private let stemPresses = StemPressListener()
    private var slideshowWatchTimer: Timer?
    private var calibration: CalibrationSession?

    func applicationDidFinishLaunching(_ notification: Notification) {
        source = simulate ? SimulatedMotionSource() : HeadphoneMotionSource()
        source.onSample = { [weak self] in self?.handle($0) }
        source.onStatus = { [weak self] in self?.statusText = $0 }

        calibratedAxes = prefs.calibration
        overlay.size = prefs.dotSize
        overlay.color = prefs.dotColor
        resetFilters()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusIcon()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        let controlOption = controlKey | optionKey
        hotKeys.register(keyCode: kVK_ANSI_P, modifiers: controlOption) { [weak self] in self?.toggle() }
        hotKeys.register(keyCode: kVK_ANSI_C, modifiers: controlOption) { [weak self] in self?.recenter() }
        hotKeys.register(keyCode: kVK_ANSI_K, modifiers: controlOption) { [weak self] in self?.startCalibration() }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.placeOverlay() }
        }

        stemPresses.onNext = { [weak self] in self?.changeSlide(.next) }
        stemPresses.onPrevious = { [weak self] in self?.changeSlide(.previous) }
        updateStemPresses()
        slideshowWatchTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStemPresses() }
        }

        if CommandLine.arguments.contains("--calibrate") {
            startCalibration()
        } else if simulate || CommandLine.arguments.contains("--show") {
            setVisible(true)
        }
    }

    // MARK: - Pointer

    @objc private func toggle() {
        setVisible(!visible)
    }

    @objc private func recenter() {
        guard calibration == nil else { return }
        source.recenter()
        resetFilters()
    }

    // MARK: - Slides

    /// Listens for AirPods presses only while a PowerPoint slideshow is on screen, so a press
    /// plays and pauses music the rest of the time.
    private func updateStemPresses() {
        stemPresses.setActive(prefs.pressChangesSlides && Displays.slideshowScreen() != nil)
    }

    private func changeSlide(_ direction: PowerPointSlides.Direction) {
        guard let error = slides.go(direction) else { return }
        statusText = error
        if visible { overlay.showMessage(error, for: 5) }
        Log.write(error)
    }

    // MARK: - Calibration

    @objc private func startCalibration() {
        if !visible { setVisible(true, showTip: false) }
        let session = CalibrationSession()
        calibration = session
        source.recenter()
        overlay.hideDot()
        showCalibrationStep(session.step)
    }

    @objc private func resetCalibration() {
        prefs.calibration = nil
        calibratedAxes = nil
        resetFilters()
    }

    private func showCalibrationStep(_ step: CalibrationSession.Step) {
        let target = step.target
        overlay.showTarget(at: PointerMapper.point(x: target.x, y: target.y, in: overlay.bounds))
        let number = step.rawValue + 1
        let total = CalibrationSession.Step.allCases.count
        overlay.showMessage("\(number)/\(total)  \(step.instruction)  ·  ⌃⌥P cancels")
    }

    private func handleCalibration(_ sample: MotionSample) {
        guard var session = calibration else { return }
        let event = session.feed(rotation: sample.rotation, speed: sample.speed, time: sample.time)
        calibration = session
        switch event {
        case .none:
            break
        case let .advanced(step, recenter):
            if recenter { source.recenter() }
            NSSound(named: "Tink")?.play()
            showCalibrationStep(step)
        case let .finished(axes):
            calibration = nil
            prefs.calibration = axes
            calibratedAxes = axes
            resetFilters()
            overlay.hideTarget()
            NSSound(named: "Glass")?.play()
            overlay.showMessage("Calibrated ✓  Look at the middle and press ⌃⌥C to recenter any time", for: 4)
        case let .failed(message):
            calibration = nil
            overlay.hideTarget()
            NSSound(named: "Basso")?.play()
            overlay.showMessage("\(message). Press ⌃⌥K to try again", for: 5)
        }
    }

    private func setVisible(_ show: Bool, showTip: Bool = true) {
        visible = show
        if show {
            placeOverlay()
            resetFilters()
            source.start()  // the first sample becomes the centre of the screen
            source.recenter()
            if showTip && calibratedAxes == nil {
                overlay.showMessage("Tip: press ⌃⌥K to calibrate for your head", for: 4)
            }
            // The slideshow may start (or move to another screen) after the pointer is switched on.
            screenCheckTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.placeOverlay() }
            }
        } else {
            screenCheckTimer?.invalidate()
            screenCheckTimer = nil
            calibration = nil
            source.stop()
            overlay.hide()
            statusText = "Pointer off"
        }
        updateStatusIcon()
    }

    private func targetScreen() -> NSScreen? {
        if let id = prefs.fixedDisplayID, let screen = Displays.screen(withID: id) { return screen }
        return Displays.slideshowScreen() ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func placeOverlay() {
        guard visible, let screen = targetScreen() else { return }
        overlay.show(on: screen)
    }

    private func handle(_ sample: MotionSample) {
        guard visible else { return }
        if calibration != nil {
            handleCalibration(sample)
            return
        }
        let axes = calibratedAxes ?? .defaults(gravity: sample.gravity, sensitivity: prefs.sensitivity)
        let target = PointerMapper.point(rotation: sample.rotation, axes: axes,
                                         in: overlay.bounds, settings: prefs.mapping)
        let x = filterX.filter(target.x, time: sample.time)
        let y = filterY.filter(target.y, time: sample.time)
        overlay.move(to: CGPoint(x: x, y: y))
    }

    private func resetFilters() {
        filterX = prefs.smoothing.makeFilter()
        filterY = prefs.smoothing.makeFilter()
    }

    private func updateStatusIcon() {
        let name = visible ? "airpodspro.chargingcase.wireless.fill" : "airpodspro"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "PointerPods")
            ?? NSImage(systemSymbolName: visible ? "circle.fill" : "circle", accessibilityDescription: "PointerPods")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.title = image == nil ? "PP" : ""
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false

        let toggleItem = NSMenuItem(title: visible ? "Hide Pointer" : "Show Pointer",
                                    action: #selector(toggle), keyEquivalent: "p")
        toggleItem.keyEquivalentModifierMask = [.control, .option]
        toggleItem.target = self
        menu.addItem(toggleItem)

        let recenterItem = NSMenuItem(title: "Recenter", action: #selector(recenter), keyEquivalent: "c")
        recenterItem.keyEquivalentModifierMask = [.control, .option]
        recenterItem.target = self
        recenterItem.isEnabled = visible
        menu.addItem(recenterItem)

        let calibrateItem = NSMenuItem(title: "Calibrate…", action: #selector(startCalibration), keyEquivalent: "k")
        calibrateItem.keyEquivalentModifierMask = [.control, .option]
        calibrateItem.target = self
        menu.addItem(calibrateItem)

        let resetItem = NSMenuItem(title: "Reset Calibration", action: #selector(resetCalibration), keyEquivalent: "")
        resetItem.target = self
        resetItem.isEnabled = calibratedAxes != nil
        menu.addItem(resetItem)

        menu.addItem(.separator())
        for line in [statusText, calibratedAxes == nil ? "Not calibrated (using defaults)" : "Calibrated"] {
            let item = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let sensitivity = submenu(calibratedAxes == nil ? "Sensitivity" : "Sensitivity (set by calibration)",
                                  Sensitivity.allCases, current: prefs.sensitivity, title: \.title) {
            [weak self] in self?.prefs.sensitivity = $0
        }
        sensitivity.isEnabled = calibratedAxes == nil
        menu.addItem(sensitivity)
        menu.addItem(submenu("Smoothing", Smoothing.allCases, current: prefs.smoothing, title: \.title) {
            [weak self] in
            self?.prefs.smoothing = $0
            self?.resetFilters()
        })
        menu.addItem(submenu("Dot Size", DotSize.allCases, current: prefs.dotSize, title: \.title) {
            [weak self] in
            self?.prefs.dotSize = $0
            self?.overlay.size = $0
        })
        menu.addItem(submenu("Dot Color", DotColor.allCases, current: prefs.dotColor, title: \.title) {
            [weak self] in
            self?.prefs.dotColor = $0
            self?.overlay.color = $0
        })
        menu.addItem(displayMenu())

        menu.addItem(checkbox("AirPods Press Changes Slides (1× next, 2× back)",
                              on: prefs.pressChangesSlides) { [weak self] in
            self?.prefs.pressChangesSlides.toggle()
            self?.updateStemPresses()
        })
        menu.addItem(checkbox("Invert Left/Right", on: prefs.invertHorizontal) { [weak self] in
            self?.prefs.invertHorizontal.toggle()
        })
        menu.addItem(checkbox("Invert Up/Down", on: prefs.invertVertical) { [weak self] in
            self?.prefs.invertVertical.toggle()
        })

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit PointerPods", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    private func displayMenu() -> NSMenuItem {
        var options: [(title: String, id: UInt32?)] = [("Automatic (PowerPoint slideshow)", nil)]
        for screen in NSScreen.screens {
            if let id = Displays.displayID(of: screen) { options.append((screen.localizedName, id)) }
        }
        let parent = NSMenuItem(title: "Display", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for option in options {
            let item = ClosureMenuItem(title: option.title) { [weak self] in
                self?.prefs.fixedDisplayID = option.id
                self?.placeOverlay()
            }
            item.state = prefs.fixedDisplayID == option.id ? .on : .off
            sub.addItem(item)
        }
        parent.submenu = sub
        return parent
    }

    private func submenu<T: Equatable>(_ title: String, _ values: [T], current: T, title label: KeyPath<T, String>,
                                       select: @escaping (T) -> Void) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for value in values {
            let item = ClosureMenuItem(title: value[keyPath: label]) { select(value) }
            item.state = value == current ? .on : .off
            sub.addItem(item)
        }
        parent.submenu = sub
        return parent
    }

    private func checkbox(_ title: String, on: Bool, toggle: @escaping () -> Void) -> NSMenuItem {
        let item = ClosureMenuItem(title: title, action: toggle)
        item.state = on ? .on : .off
        return item
    }
}

/// A menu item that runs a closure.
private final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, action handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { handler() }
}
