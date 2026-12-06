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
    private var headAxes: PointerAxes?
    private var handBeam: BeamCalibration?
    private let slides = PowerPointSlides()
    private let stemPresses = StemPressListener()
    private var slideshowWatchTimer: Timer?
    private var calibration: CalibrationSession?
    private var mode = ControlMode.head
    private var recentDisconnects: [Date] = []
    private var lastDropoutWarning: Date?
    private var gestures = GestureDetector()
    private var slideshowRunning = false
    /// The screen the slideshow was last seen on, and how many checks in a row missed it since.
    private var slideshowScreen: NSScreen?
    private var missedSlideshowChecks = 0
    /// Recent dot positions, so a gesture can put the dot back where it was before the hand moved.
    private var dotHistory: [(time: TimeInterval, point: CGPoint)] = []
    private var dotFrozenUntil: TimeInterval = 0
    private var recorder: GestureRecorder?
    private let welcome = WelcomeController()
    /// True while the pointer was switched on by Auto-Show with Slideshow.
    private var autoShownForSlideshow = false
    /// The fast turn going on right now (peak speed and peak vertical part), for the log.
    private var fastTurn: (start: TimeInterval, peak: Double, vertical: Double, samples: Int, fired: Bool)?

    private static let earDetectionHint =
        "Turn off Automatic Ear Detection: System Settings › Bluetooth › ⓘ next to your AirPods"

    func applicationDidFinishLaunching(_ notification: Notification) {
        source = simulate ? SimulatedMotionSource() : HeadphoneMotionSource()
        source.onSample = { [weak self] in self?.handle($0) }
        source.onStatus = { [weak self] in self?.statusText = $0 }
        source.onConnectionChange = { [weak self] in self?.connectionChanged($0) }

        mode = prefs.controlMode
        headAxes = prefs.headCalibration
        handBeam = prefs.handCalibration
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

        if let i = CommandLine.arguments.firstIndex(of: "--record-gestures") {
            let next = CommandLine.arguments.dropFirst(i + 1).first
            startGestureRecording(part: next == "2" ? 2 : 1)
        } else if CommandLine.arguments.contains("--calibrate") {
            startCalibration()
        } else if simulate || CommandLine.arguments.contains("--show") {
            setVisible(true)
        }

        if prefs.welcomeAtLaunch || !prefs.hasSeenWelcome {
            welcome.showWelcome()
        }
    }

    // MARK: - Pointer

    @objc private func toggle() {
        autoShownForSlideshow = false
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
        updateSlideshowRunning()
        stemPresses.setActive(prefs.pressChangesSlides && slideshowRunning && recorder == nil)
        updateAutoShow()
        updateMotion()
    }

    /// With *Auto-Show Pointer with Slideshow*, the dot appears when a PowerPoint slideshow
    /// starts and hides again when it ends. Only a pointer that was auto-shown is auto-hidden,
    /// so one the user switched on by hand stays on.
    private func updateAutoShow() {
        guard prefs.autoShowWithSlideshow else { return }
        if slideshowRunning, !visible, calibration == nil, recorder == nil {
            setVisible(true, showTip: false)
            autoShownForSlideshow = true
        } else if !slideshowRunning, visible, autoShownForSlideshow, calibration == nil, recorder == nil {
            autoShownForSlideshow = false
            setVisible(false)
        }
    }

    /// A slideshow counts as running while a PowerPoint window covers a whole screen. Animations
    /// (and Mission Control) shrink that window for a moment, so one miss isn't trusted: PowerPoint
    /// is asked directly, and if it can't answer the slideshow counts as gone after three misses.
    private func updateSlideshowRunning() {
        if let screen = Displays.slideshowScreen() {
            if missedSlideshowChecks > 0 { Log.write("slideshow window back after \(missedSlideshowChecks) missed checks") }
            slideshowRunning = true
            slideshowScreen = screen
            missedSlideshowChecks = 0
            return
        }
        guard slideshowRunning else { return }
        missedSlideshowChecks += 1
        let open = slides.isSlideshowOpen()
        if missedSlideshowChecks == 1, open != false {
            Log.write("slideshow window not covering the screen; PowerPoint says open: \(open.map { "\($0)" } ?? "no answer")")
        }
        if open == false || (open == nil && missedSlideshowChecks >= 3) {
            slideshowRunning = false
            slideshowScreen = nil
            missedSlideshowChecks = 0
        }
    }

    /// Hand gestures (double tap, flick) work during a slideshow even while the dot is hidden.
    private var gesturesActive: Bool {
        mode == .hand && prefs.gesturesChangeSlides && slideshowRunning && recorder == nil
    }

    // MARK: - Gesture recording

    @objc private func recordPart1() { startGestureRecording(part: 1) }
    @objc private func recordPart2() { startGestureRecording(part: 2) }

    private func startGestureRecording(part: Int) {
        guard recorder == nil else { return }
        do {
            let recorder = try GestureRecorder(part: part)
            self.recorder = recorder
            recorder.onShow = { [weak self] in self?.overlay.showMessage($0) }
            recorder.onFinish = { [weak self] url in
                guard let self else { return }
                Log.write("gesture recording saved: \(url.path)")
                self.recorder = nil
                self.overlay.showMessage("Saved \(url.lastPathComponent). Thank you!", for: 5)
                self.updateStemPresses()
            }
            gestures = GestureDetector()
            calibration = nil
            if !visible { setVisible(true, showTip: false) }
            updateStemPresses()
            Log.write("gesture recording started: \(recorder.url.path)")
            recorder.start()
        } catch {
            overlay.showMessage("Could not start recording: \(error.localizedDescription)", for: 5)
        }
    }

    /// Motion runs while the dot is shown, or while hand gestures are listened for.
    private func updateMotion() {
        if visible || gesturesActive { source.start() } else { source.stop() }
    }

    private func handleGesture(_ gesture: GestureDetector.Gesture, time: TimeInterval) {
        switch gesture {
        case .doubleTap:
            Log.write("double tap -> next slide")
            changeSlide(.next)
        case .flick(let side):
            let next = (side == .right) != prefs.swapFlicks
            Log.write("flick \(side) -> \(next ? "next" : "previous") slide")
            // A flick turns the AirPod a lot: keep the dot where it was just before.
            freezeDot(lookBack: 0.3, for: 0.7, now: time)
            changeSlide(next ? .next : .previous)
        }
    }

    /// Logs every fast turn (above 6 rad/s) with its peak speed and vertical part, and whether it
    /// was a flick, so near misses and false flicks can be tuned later.
    private func logFastTurns(_ sample: MotionSample, fired: Bool) {
        let vertical = sample.rotationRateVector.dot(-sample.currentGravity.normalized)
        if sample.speed > 6 {
            var turn = fastTurn ?? (sample.time, 0, 0, 0, false)
            turn.peak = max(turn.peak, sample.speed)
            if abs(vertical) > abs(turn.vertical) { turn.vertical = vertical }
            turn.samples += 1
            turn.fired = turn.fired || fired
            fastTurn = turn
        } else if let turn = fastTurn {
            fastTurn = nil
            Log.write(String(format: "fast turn: %d samples, peak %.1f rad/s, vertical %.1f -> %@",
                             turn.samples, turn.peak, turn.vertical, turn.fired ? "flick" : "nothing"))
        }
    }

    /// Holds the dot where it was just before a flick, so the gesture doesn't make it jump.
    private func freezeDot(lookBack: TimeInterval, for duration: TimeInterval, now: TimeInterval) {
        guard visible else { return }
        if let before = dotHistory.last(where: { $0.time <= now - lookBack }) {
            overlay.move(to: before.point)
        }
        dotFrozenUntil = now + duration
    }

    private func changeSlide(_ direction: PowerPointSlides.Direction) {
        guard let error = slides.go(direction) else { return }
        statusText = error
        if visible { overlay.showMessage(error, for: 5) }
        Log.write(error)
    }

    // MARK: - Welcome, about and updates

    @objc private func showWelcome() {
        NSApp.activate(ignoringOtherApps: true)
        welcome.showWelcome()
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let credits = NSAttributedString(string: """
        Your AirPods are the laser pointer.

        Point at your slides by turning your head — or by holding an AirPod like a laser \
        pointer. Squeeze the stem to change slides. Nothing leaves your Mac.

        Inspired by MousePods for Linux.
        """)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    @objc private func checkForUpdates() {
        NSWorkspace.shared.open(Links.releases)
    }

    @objc private func toggleLaunchAtLogin() {
        guard let error = LaunchAtLogin.set(!LaunchAtLogin.isEnabled) else { return }
        let alert = NSAlert()
        alert.messageText = "Launch at Login"
        alert.informativeText = "PointerPods needs to be in /Applications or ~/Applications for this.\n(\(error))"
        alert.runModal()
    }

    // MARK: - Calibration

    @objc private func startCalibration() {
        if !visible { setVisible(true, showTip: false) }
        let session = CalibrationSession(handHeld: mode == .hand)
        calibration = session
        source.recenter()
        overlay.hideDot()
        showCalibrationStep(session)
    }

    @objc private func resetCalibration() {
        switch mode {
        case .head: prefs.headCalibration = nil; headAxes = nil
        case .hand: prefs.handCalibration = nil; handBeam = nil
        }
        resetFilters()
    }

    private var isCalibrated: Bool { mode == .hand ? handBeam != nil : headAxes != nil }

    // MARK: - Head or hand

    private func setMode(_ newMode: ControlMode) {
        guard newMode != mode else { return }
        mode = newMode
        prefs.controlMode = newMode
        calibration = nil
        overlay.hideTarget()
        source.recenter()
        resetFilters()
        Log.write("mode: \(newMode.rawValue)")
        updateMotion()
        if newMode == .hand { explainHandMode() }
    }

    private func explainHandMode() {
        let alert = NSAlert()
        alert.messageText = "Point with an AirPod in your hand"
        alert.informativeText = """
        1. Turn off Automatic Ear Detection (System Settings › Bluetooth › ⓘ next to your AirPods). \
        Otherwise the AirPod stops sending motion as soon as it leaves your ear.
        2. Put the other AirPod in the case, so the Mac follows the one in your hand.
        3. Press ⌃⌥K to calibrate: hold the AirPod like a laser pointer and point with your whole \
        arm at the middle and then at the four corners. Your hand calibration is kept separately \
        from your head calibration.

        During a slideshow, double-tap the AirPod or flick your wrist to the right for the next \
        slide, and flick to the left for the previous one. This works even while the dot is hidden.
        """
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Open Bluetooth Settings")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Repeated dropouts while pointing usually mean Automatic Ear Detection is on and the
    /// AirPod is out of the ear.
    private func connectionChanged(_ connected: Bool) {
        // macOS sends "pause" when the AirPods' audio route changes: not a press.
        stemPresses.ignore(for: 2)
        guard !connected else { return }
        let now = Date()
        recentDisconnects = recentDisconnects.filter { now.timeIntervalSince($0) < 30 } + [now]
        guard visible, recentDisconnects.count >= 3,
              lastDropoutWarning.map({ now.timeIntervalSince($0) > 60 }) ?? true
        else { return }
        lastDropoutWarning = now
        Log.write("AirPods keep dropping out: suggesting to turn off ear detection")
        overlay.showMessage(Self.earDetectionHint, for: 7)
    }

    private func showCalibrationStep(_ session: CalibrationSession) {
        let target = session.step.target
        overlay.showTarget(at: PointerMapper.point(x: target.x, y: target.y, in: overlay.bounds))
        overlay.showMessage("\(session.stepNumber)/\(session.steps.count)  "
            + "\(session.step.instruction(handHeld: session.handHeld))  ·  ⌃⌥P cancels")
    }

    private func handleCalibration(_ sample: MotionSample) {
        guard var session = calibration else { return }
        let event = session.feed(rotation: sample.rotation, attitude: sample.attitude,
                                 speed: sample.speed, time: sample.time)
        calibration = session
        switch event {
        case .none:
            break
        case let .advanced(_, recenter):
            if recenter { source.recenter() }
            NSSound(named: "Tink")?.play()
            showCalibrationStep(session)
        case let .finished(result):
            calibration = nil
            switch result {
            case let .head(axes): prefs.headCalibration = axes; headAxes = axes
            case let .hand(beam): prefs.handCalibration = beam; handBeam = beam
            }
            resetFilters()
            overlay.hideTarget()
            NSSound(named: "Glass")?.play()
            let aim = mode == .hand ? "Point at the middle" : "Look at the middle"
            overlay.showMessage("Calibrated ✓  \(aim) and press ⌃⌥C to recenter any time", for: 4)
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
            if showTip && !isCalibrated {
                let what = mode == .hand ? "the AirPod in your hand" : "your head"
                overlay.showMessage("Tip: press ⌃⌥K to calibrate for \(what)", for: 4)
            }
            // The slideshow may start (or move to another screen) after the pointer is switched on.
            screenCheckTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.placeOverlay() }
            }
        } else {
            screenCheckTimer?.invalidate()
            screenCheckTimer = nil
            calibration = nil
            recorder?.stop()
            updateMotion()
            overlay.hide()
            statusText = "Pointer off"
        }
        updateStatusIcon()
    }

    private func targetScreen() -> NSScreen? {
        if let id = prefs.fixedDisplayID, let screen = Displays.screen(withID: id) { return screen }
        // Keep the dot on the slideshow's screen while an animation hides its window for a moment.
        return Displays.slideshowScreen() ?? (slideshowRunning ? slideshowScreen : nil)
            ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func placeOverlay() {
        guard visible, let screen = targetScreen() else { return }
        overlay.show(on: screen)
    }

    private func handle(_ sample: MotionSample) {
        if let recorder {
            // Only show what was recognised: no slide changes, no frozen dot.
            let seen = gestures.feed(acceleration: sample.accelerationVector, rotationRate: sample.rotationRateVector,
                                     gravity: sample.currentGravity, time: sample.time)
            recorder.record(sample, detected: seen)
        } else if gesturesActive, calibration == nil {
            let gesture = gestures.feed(acceleration: sample.accelerationVector, rotationRate: sample.rotationRateVector,
                                        gravity: sample.currentGravity, time: sample.time)
            logFastTurns(sample, fired: gesture.map { if case .flick = $0 { true } else { false } } ?? false)
            if let gesture { handleGesture(gesture, time: sample.time) }
        }
        guard visible else { return }
        if sample.deviceChanged {
            resetFilters()
            if calibration != nil {
                // The centre of this calibration belonged to the other AirPod: start over.
                overlay.showMessage("The AirPod changed, so calibration starts again", for: 3)
                startCalibration()
                return
            }
        }
        if calibration != nil {
            handleCalibration(sample)
            return
        }
        let target: CGPoint
        if mode == .hand, let handBeam {
            let p = handBeam.position(attitude: sample.attitude, reference: sample.referenceAttitude)
            target = PointerMapper.point(x: p.x, y: p.y, in: overlay.bounds, settings: prefs.mapping)
        } else {
            let axes = (mode == .head ? headAxes : nil)
                ?? .defaults(gravity: sample.gravity, sensitivity: prefs.sensitivity)
            target = PointerMapper.point(rotation: sample.rotation, axes: axes,
                                         in: overlay.bounds, settings: prefs.mapping)
        }
        let x = filterX.filter(target.x, time: sample.time)
        let y = filterY.filter(target.y, time: sample.time)
        let point = CGPoint(x: x, y: y)
        dotHistory.append((sample.time, point))
        dotHistory.removeAll { sample.time - $0.time > 0.5 }
        guard sample.time >= dotFrozenUntil else { return }
        overlay.move(to: point)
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
        statusItem.button?.toolTip = "PointerPods — your AirPods are the laser pointer"
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false

        // Status at a glance.
        let statusItem = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)
        let modeName = mode == .hand ? "hand" : "head"
        let calibrationItem = NSMenuItem(title: isCalibrated ? "Calibrated · \(modeName) mode"
                                                             : "Not calibrated · \(modeName) mode",
                                         action: nil, keyEquivalent: "")
        calibrationItem.isEnabled = false
        menu.addItem(calibrationItem)

        menu.addItem(.separator())
        menu.addItem(section("Pointer"))

        let toggleItem = NSMenuItem(title: visible ? "Hide Pointer" : "Show Pointer",
                                    action: #selector(toggle), keyEquivalent: "p")
        toggleItem.keyEquivalentModifierMask = [.control, .option]
        toggleItem.target = self
        menu.addItem(toggleItem)

        let recenterItem = NSMenuItem(title: "Recenter", action: #selector(recenter), keyEquivalent: "c")
        recenterItem.keyEquivalentModifierMask = [.control, .option]
        recenterItem.target = self
        recenterItem.isEnabled = visible
        recenterItem.toolTip = "Put the dot back in the middle — look at the middle of the slide"
        menu.addItem(recenterItem)

        let calibrateItem = NSMenuItem(title: "Calibrate…", action: #selector(startCalibration), keyEquivalent: "k")
        calibrateItem.keyEquivalentModifierMask = [.control, .option]
        calibrateItem.target = self
        calibrateItem.toolTip = "Look at the rings that appear and hold still on each one"
        menu.addItem(calibrateItem)

        let resetItem = NSMenuItem(title: "Reset Calibration", action: #selector(resetCalibration), keyEquivalent: "")
        resetItem.target = self
        resetItem.isEnabled = isCalibrated
        menu.addItem(resetItem)

        menu.addItem(.separator())
        menu.addItem(section("Setup"))
        menu.addItem(submenu("Point With AirPods", ControlMode.allCases, current: mode, title: \.title) {
            [weak self] in self?.setMode($0)
        })
        menu.addItem(displayMenu())

        menu.addItem(.separator())
        menu.addItem(section("Settings"))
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
        let sensitivity = submenu(isCalibrated ? "Sensitivity (set by calibration)" : "Sensitivity",
                                  Sensitivity.allCases, current: prefs.sensitivity, title: \.title) {
            [weak self] in self?.prefs.sensitivity = $0
        }
        sensitivity.isEnabled = !isCalibrated
        menu.addItem(sensitivity)
        menu.addItem(submenu("Smoothing", Smoothing.allCases, current: prefs.smoothing, title: \.title) {
            [weak self] in
            self?.prefs.smoothing = $0
            self?.resetFilters()
        })
        menu.addItem(checkbox("Invert Left/Right", on: prefs.invertHorizontal) { [weak self] in
            self?.prefs.invertHorizontal.toggle()
        })
        menu.addItem(checkbox("Invert Up/Down", on: prefs.invertVertical) { [weak self] in
            self?.prefs.invertVertical.toggle()
        })

        menu.addItem(.separator())
        menu.addItem(section("Slide Control"))
        let pressItem = checkbox("AirPods Press Changes Slides", on: prefs.pressChangesSlides) { [weak self] in
            self?.prefs.pressChangesSlides.toggle()
            self?.updateStemPresses()
        }
        pressItem.toolTip = "Squeeze the stem once for the next slide, twice for the previous one — during a slideshow"
        menu.addItem(pressItem)
        let gestureItem = checkbox("In-Hand Gestures Change Slides", on: prefs.gesturesChangeSlides) { [weak self] in
            self?.prefs.gesturesChangeSlides.toggle()
            self?.updateMotion()
        }
        gestureItem.isEnabled = mode == .hand
        gestureItem.toolTip = "Double-tap the AirPod or flick your wrist — hand mode only"
        menu.addItem(gestureItem)
        let swapItem = checkbox("Swap Flick Directions", on: prefs.swapFlicks) { [weak self] in
            self?.prefs.swapFlicks.toggle()
        }
        swapItem.isEnabled = mode == .hand
        menu.addItem(swapItem)
        let autoShowItem = checkbox("Auto-Show Pointer with Slideshow", on: prefs.autoShowWithSlideshow) {
            [weak self] in
            guard let self else { return }
            self.prefs.autoShowWithSlideshow.toggle()
            self.updateStemPresses()
        }
        autoShowItem.toolTip = "Show the dot when PowerPoint starts a slideshow, hide it when the slideshow ends"
        menu.addItem(autoShowItem)
        menu.addItem(gesturesRecordingMenu())

        menu.addItem(.separator())
        menu.addItem(section("App"))
        menu.addItem(checkbox("Launch at Login", on: LaunchAtLogin.isEnabled) { [weak self] in
            self?.toggleLaunchAtLogin()
        })
        let welcomeItem = NSMenuItem(title: "Welcome & Quick Start…", action: #selector(showWelcome), keyEquivalent: "")
        welcomeItem.target = self
        menu.addItem(welcomeItem)
        let updatesItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        updatesItem.target = self
        menu.addItem(updatesItem)
        let aboutItem = NSMenuItem(title: "About PointerPods", action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit PointerPods", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    /// A small grey section header. Keeps the menu scannable without extra separators.
    private func section(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        item.attributedTitle = NSAttributedString(string: title.uppercased(), attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor,
            .kern: 0.6,
        ])
        item.isEnabled = false
        return item
    }

    private func gesturesRecordingMenu() -> NSMenuItem {
        let parent = NSMenuItem(title: "Record Gestures…", action: nil, keyEquivalent: "")
        parent.toolTip = "Guided recordings of your gestures, saved so the detector can be tuned"
        let sub = NSMenu()
        let parts: [(String, () -> Void)] = [
            ("Part 1 (≈2½ min)…", { [weak self] in _ = self?.recordPart1() }),
            ("Part 2 (≈2½ min)…", { [weak self] in _ = self?.recordPart2() }),
        ]
        for (title, handler) in parts {
            let item = ClosureMenuItem(title: title, action: handler)
            item.isEnabled = recorder == nil
            sub.addItem(item)
        }
        parent.submenu = sub
        return parent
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
