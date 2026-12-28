import AppKit
import Carbon.HIToolbox
import PointerCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let prefs = Preferences()
    private let overlay = OverlayController()
    private let hotKeys = HotKeys()
    private let slides = PowerPointSlides()
    private let stemPresses = StemPressListener()
    private let simulate = CommandLine.arguments.contains("--simulate")

    private var source: MotionSource!
    private var statusItem: NSStatusItem!
    private var mode = ControlMode.air
    private var headAxes: PointerAxes?
    private var handBeam: BeamCalibration? { didSet { airMouse.beam = handBeam?.beam ?? AirMouse.typicalBeam } }
    private var airMouse = AirMouse()
    private var calibration: CalibrationSession?
    private var gestures = GestureDetector()
    private var recorder: GestureRecorder?
    private var accuracy: AccuracyTest?
    private let setup = SetupController()

    /// Smoothing per sample, then smooth playback at the display's frame rate.
    private var filterX = Smoothing.lightest.makeFilter()
    private var filterY = Smoothing.lightest.makeFilter()
    private var playback = DotPlayback()
    /// Recent dot positions, so a flick can put the dot back where it was before the wrist turned.
    private var dotHistory: [(time: TimeInterval, point: CGPoint)] = []
    private var frozen: (until: TimeInterval, point: CGPoint)?

    private var visible = false
    private var statusText = "Pointer off"
    private var screenCheckTimer: Timer?
    private var slideshowTimer: Timer?
    private var slideshowRunning = false
    private var slideshowWasRunning = false
    /// The screen the slideshow was last seen on, and how many checks in a row missed it since.
    private var slideshowScreen: NSScreen?
    private var missedSlideshowChecks = 0
    /// The pointer was switched on because a slideshow started, so it goes off when it ends.
    private var shownForSlideshow = false
    private var recentDisconnects: [Date] = []
    private var lastPlaybackLog: TimeInterval = 0
    private var framesDrawn = 0, framesHeld = 0
    private var lastDropoutWarning: Date?

    func applicationDidFinishLaunching(_ notification: Notification) {
        source = simulate ? SimulatedMotionSource() : HeadphoneMotionSource()
        source.onSample = { [weak self] in self?.handle($0) }
        source.onStatus = { [weak self] in self?.statusText = $0 }
        source.onConnectionChange = { [weak self] in self?.connectionChanged($0) }
        overlay.onFrame = { [weak self] in self?.drawFrame(at: $0) }

        mode = prefs.controlMode
        headAxes = prefs.headCalibration
        handBeam = prefs.handCalibration

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusIcon()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        let controlOption = controlKey | optionKey
        hotKeys.register(keyCode: kVK_ANSI_P, modifiers: controlOption) { [weak self] in self?.toggle() }
        hotKeys.register(keyCode: kVK_ANSI_C, modifiers: controlOption) { [weak self] in self?.recenter() }
        hotKeys.register(keyCode: kVK_ANSI_K, modifiers: controlOption) { [weak self] in self?.startCalibration() }
        hotKeys.register(keyCode: kVK_ANSI_S, modifiers: controlOption) { [weak self] in self?.nextSmoothing() }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.placeOverlay() }
        }

        stemPresses.onNext = { [weak self] in self?.changeSlide(.next) }
        stemPresses.onPrevious = { [weak self] in self?.changeSlide(.previous) }
        checkSlideshow()
        slideshowTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkSlideshow() }
        }

        if let i = CommandLine.arguments.firstIndex(of: "--record-gestures") {
            startRecording(part: CommandLine.arguments.dropFirst(i + 1).first.flatMap(Int.init) ?? 1)
        } else if CommandLine.arguments.contains("--calibrate") {
            startCalibration()
        } else if CommandLine.arguments.contains("--setup") || (!simulate && !prefs.hasSeenSetup && headAxes == nil && handBeam == nil) {
            showSetup()
        } else if simulate || CommandLine.arguments.contains("--show") {
            setVisible(true)
        }
    }

    // MARK: - Pointer

    @objc private func toggle() {
        shownForSlideshow = false
        setVisible(!visible)
    }

    @objc private func recenter() {
        guard calibration == nil else { return }
        if let accuracy {
            if accuracy.started { accuracy.togglePause() } else { accuracy.start() }
            showAccuracyTarget(accuracy)
            return
        }
        source.recenter()
        airMouse.place()
        resetSmoothing()
    }

    /// For comparing the steps while pointing.
    private func nextSmoothing() {
        guard visible, calibration == nil, accuracy == nil, recorder == nil else { return }
        setSmoothing(prefs.smoothing.next)
        overlay.showMessage("\(prefs.smoothing.rawValue) / \(Smoothing.allCases.count)", lead: "Smoothing", for: 2)
    }

    private func setSmoothing(_ smoothing: Smoothing) {
        prefs.smoothing = smoothing
        resetSmoothing()
        Log.write("smoothing: \(smoothing.rawValue)")
    }

    private func setVisible(_ show: Bool, showTip: Bool = true) {
        visible = show
        if show {
            placeOverlay()
            airMouse.place()
            resetSmoothing()
            source.start()  // the first sample becomes the centre of the screen
            source.recenter()
            if showTip && !isCalibrated {
                let what = mode.isHand ? "the AirPod in your hand" : "your head"
                overlay.showMessage("Press ⌃⌥K to calibrate for \(what)", lead: "Tip", for: 4)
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
            accuracy = nil
            updateMotion()
            overlay.hide()
            statusText = "Pointer off"
        }
        updateStatusIcon()
    }

    /// Motion runs while the dot is shown, while hand gestures are listened for, and during the setup.
    private func updateMotion() {
        if visible || gesturesActive || setup.model != nil { source.start() } else { source.stop() }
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

    private func resetSmoothing() {
        filterX = prefs.smoothing.makeFilter(screenWidth: overlay.bounds.width)
        filterY = filterX
        playback.reset()
        frozen = nil
    }

    private func handle(_ sample: MotionSample) {
        if let recorder {
            let seen = gestures.feed(acceleration: sample.accelerationVector, rotationRate: sample.rotationRateVector,
                                     gravity: sample.currentGravity, time: sample.time)
            recorder.record(sample, detected: seen)
        } else if gesturesActive, calibration == nil,
           let gesture = gestures.feed(acceleration: sample.accelerationVector, rotationRate: sample.rotationRateVector,
                                       gravity: sample.currentGravity, time: sample.time) {
            handleGesture(gesture, time: sample.time)
        }
        setup.model?.feed(sample)
        guard visible else { return }
        if sample.deviceChanged {
            airMouse.rest()
            resetSmoothing()
            if accuracy != nil {
                accuracy = nil
                overlay.hideTarget()
                overlay.showMessage("The AirPod changed, so the test stopped", for: 5)
                return
            }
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
        if accuracy != nil {
            handleAccuracyTest(sample)
            return
        }

        let target: CGPoint
        if mode == .air {
            // While a flick changes the slide, the dot stays.
            if let frozen, sample.time < frozen.until { airMouse.rest() }
            let p = airMouse.move(attitude: sample.attitude, time: sample.time,
                                  aspect: overlay.bounds.width / max(overlay.bounds.height, 1))
            target = PointerMapper.point(x: p.x, y: p.y, in: overlay.bounds)
        } else if mode == .hand, let handBeam {
            let p = handBeam.position(attitude: sample.attitude, reference: sample.referenceAttitude)
            target = PointerMapper.point(x: p.x, y: p.y, in: overlay.bounds)
        } else {
            let axes = (mode == .head ? headAxes : nil) ?? .defaults(gravity: sample.gravity, sensitivity: .medium)
            target = PointerMapper.point(rotation: sample.rotation, axes: axes, in: overlay.bounds)
        }
        var point = CGPoint(x: filterX.filter(target.x, time: sample.time),
                            y: filterY.filter(target.y, time: sample.time))
        dotHistory.append((sample.time, point))
        dotHistory.removeAll { sample.time - $0.time > 0.5 }
        if let frozen {
            if sample.time < frozen.until { point = frozen.point } else { self.frozen = nil }
        }
        playback.push(.init(point.x, point.y), time: sample.time, arrival: CACurrentMediaTime())
    }

    /// Called once per display frame while the overlay is on screen.
    private func drawFrame(at time: CFTimeInterval) {
        guard visible, calibration == nil, accuracy == nil, let p = playback.position(at: time) else { return }
        overlay.move(to: CGPoint(x: p.x, y: p.y))
        framesDrawn += 1
        if playback.isHolding(at: time) { framesHeld += 1 }
        if time - lastPlaybackLog > 30 {
            // Held frames ran out of samples and showed the dot standing still: few is smooth.
            Log.write(String(format: "playback: %d frames, %d held, delay %.0f ms, latency %.0f ms",
                             framesDrawn, framesHeld, playback.delay * 1000, (playback.clockOffset ?? 0) * 1000))
            lastPlaybackLog = time
            framesDrawn = 0
            framesHeld = 0
        }
    }

    private func updateStatusIcon() {
        statusItem.button?.image = Theme.menuBarIcon(active: visible)
    }

    // MARK: - Slides

    /// A slideshow counts as running while a PowerPoint window covers a whole screen. Animations
    /// (and Mission Control) shrink that window for a moment, so one miss isn't trusted: PowerPoint
    /// is asked directly, and if it can't answer the slideshow counts as gone after three misses.
    private func checkSlideshow() {
        if let screen = Displays.slideshowScreen() {
            slideshowRunning = true
            slideshowScreen = screen
            missedSlideshowChecks = 0
        } else if slideshowRunning {
            missedSlideshowChecks += 1
            let open = slides.isSlideshowOpen()
            if open == false || (open == nil && missedSlideshowChecks >= 3) {
                slideshowRunning = false
                slideshowScreen = nil
                missedSlideshowChecks = 0
            }
        }
        // Stem presses change slides only during a slideshow, so they play and pause music otherwise.
        stemPresses.setActive(slideshowRunning && recorder == nil)
        // The dot appears when a slideshow starts and goes again when it ends, unless it was
        // switched on by hand. Hiding it with ⌃⌥P during the slideshow keeps it hidden.
        if slideshowRunning, !slideshowWasRunning, !visible, calibration == nil {
            setVisible(true, showTip: false)
            shownForSlideshow = true
        } else if !slideshowRunning, visible, shownForSlideshow, calibration == nil, recorder == nil {
            shownForSlideshow = false
            setVisible(false)
        }
        slideshowWasRunning = slideshowRunning
        updateMotion()
    }

    /// Hand gestures (double tap, flick) work during a slideshow even while the dot is hidden.
    private var gesturesActive: Bool { mode.isHand && slideshowRunning }

    private func handleGesture(_ gesture: GestureDetector.Gesture, time: TimeInterval) {
        switch gesture {
        case .doubleTap:
            Log.write("double tap -> next slide")
            changeSlide(.next)
        case .flick(let side):
            Log.write("flick \(side) -> \(side == .right ? "next" : "previous") slide")
            // A flick turns the AirPod a lot: hold the dot where it was just before.
            if let before = dotHistory.last(where: { $0.time <= time - 0.3 }) {
                frozen = (time + 0.7, before.point)
                let b = overlay.bounds
                if b.width > 0, b.height > 0 {
                    airMouse.place(x: (before.point.x - b.midX) / b.width * 2, y: (before.point.y - b.midY) / b.height * 2)
                }
            }
            changeSlide(side == .right ? .next : .previous)
        }
    }

    private func changeSlide(_ direction: PowerPointSlides.Direction) {
        guard let error = slides.go(direction) else { return }
        statusText = error
        if visible { overlay.showMessage(error, for: 5) }
        Log.write(error)
    }

    // MARK: - Gesture recording

    /// For tuning the detector: shows what to do and saves the labelled motion. No slides change.
    private func startRecording(part: Int) {
        guard recorder == nil else { return }
        do {
            let recorder = try GestureRecorder(part: part)
            recorder.onShow = { [weak self] in self?.overlay.showMessage($0) }
            recorder.onFinish = { [weak self] in
                guard let self, let recorder = self.recorder else { return }
                self.recorder = nil
                self.gestures = GestureDetector()
                Log.write("gesture recording: \(recorder.samples) samples in \(recorder.url.path)")
                self.overlay.showMessage(recorder.samples > 0 ? "Saved, thank you!" : "The AirPods sent no motion, so nothing was recorded",
                                         for: 5)
                self.checkSlideshow()
            }
            calibration = nil
            accuracy = nil
            overlay.hideTarget()
            gestures = GestureDetector()
            self.recorder = recorder
            if !visible { setVisible(true, showTip: false) }
            checkSlideshow()
            recorder.start()
        } catch {
            Log.write("could not record gestures: \(error.localizedDescription)")
        }
    }

    // MARK: - Accuracy test

    private func startAccuracyTest(_ targets: [AccuracyTest.Target]) {
        guard recorder == nil else { return }
        calibration = nil
        if !visible { setVisible(true, showTip: false) }
        guard let test = try? AccuracyTest(targets: targets, beam: mode == .hand ? handBeam : nil, screen: overlay.bounds.size)
        else { return }
        accuracy = test
        overlay.hideDot()
        showAccuracyTarget(test)
    }

    private func showAccuracyTarget(_ test: AccuracyTest) {
        overlay.showTarget(at: PointerMapper.point(x: test.target.x, y: test.target.y, in: overlay.bounds))
        let text = if !test.started { "Point at the ring in the middle, then press ⌃⌥C to start  ·  ⌃⌥P cancels" }
            else if test.paused { "Paused. Rest your arm, then point at the ring and press ⌃⌥C" }
            else { "Point at the ring and hold still  ·  ⌃⌥C pauses" }
        overlay.showMessage(text, lead: "\(test.index + 1) / \(test.targets.count)")
    }

    private func handleAccuracyTest(_ sample: MotionSample) {
        guard let test = accuracy else { return }
        switch test.feed(sample) {
        case .waiting: break
        case let .holding(progress): overlay.setTargetProgress(progress)
        case .next:
            NSSound(named: "Tink")?.play()
            overlay.completeTarget()
            showAccuracyTarget(test)
        case .finished:
            accuracy = nil
            overlay.completeTarget()
            NSSound(named: "Glass")?.play()
            resetSmoothing()
            source.recenter()
            var result = "Saved, thank you!"
            if let handBeam, mode == .hand {
                let misses = test.misses(with: handBeam).map { hypot($0.x * overlay.bounds.width, $0.y * overlay.bounds.height) }
                let average = misses.reduce(0, +) / Double(max(misses.count, 1))
                Log.write(String(format: "accuracy test: average miss %.0f pt, rings %@", average,
                                 misses.map { String(format: "%.0f", $0) }.joined(separator: " ")))
                result = String(format: "Without seeing the dot, you were %.0f %% of the screen's width off on average",
                                average / overlay.bounds.width * 100)
            }
            overlay.showMessage(result, for: 6)
        }
    }

    // MARK: - Calibration

    @objc private func startCalibration() {
        guard recorder == nil else { return }
        accuracy = nil
        if !visible { setVisible(true, showTip: false) }
        let session = CalibrationSession(handHeld: mode.isHand)
        calibration = session
        source.recenter()
        overlay.hideDot()
        showCalibrationStep(session)
    }

    @objc private func resetCalibration() {
        switch mode {
        case .head: prefs.headCalibration = nil; headAxes = nil
        case .hand, .air: prefs.handCalibration = nil; handBeam = nil
        }
        resetSmoothing()
    }

    /// The air mouse works without a calibration.
    private var isCalibrated: Bool {
        switch mode {
        case .head: headAxes != nil
        case .hand: handBeam != nil
        case .air: true
        }
    }

    private func showCalibrationStep(_ session: CalibrationSession) {
        let target = session.step.target
        overlay.showTarget(at: PointerMapper.point(x: target.x, y: target.y, in: overlay.bounds))
        let cancel = session.stepNumber == 1 ? "  ·  ⌃⌥P cancels" : ""
        overlay.showMessage(session.step.instruction(handHeld: session.handHeld) + cancel,
                            lead: "\(session.stepNumber) / \(session.steps.count)")
    }

    private func handleCalibration(_ sample: MotionSample) {
        guard var session = calibration else { return }
        let event = session.feed(rotation: sample.rotation, attitude: sample.attitude,
                                 speed: sample.speed, time: sample.time)
        calibration = session
        switch event {
        case .none:
            overlay.setTargetProgress(session.holdProgress)
        case let .advanced(_, recenter):
            if recenter { source.recenter() }
            NSSound(named: "Tink")?.play()
            overlay.completeTarget()
            showCalibrationStep(session)
        case let .finished(result):
            calibration = nil
            switch result {
            case let .head(axes): prefs.headCalibration = axes; headAxes = axes
            case let .hand(beam): prefs.handCalibration = beam; handBeam = beam
            }
            airMouse.place()
            resetSmoothing()
            overlay.completeTarget()
            NSSound(named: "Glass")?.play()
            let aim = mode.isHand ? "Point at the middle" : "Look at the middle"
            overlay.showMessage("\(aim) and press ⌃⌥C to recenter any time", lead: "Calibrated", for: 4)
        case let .failed(message):
            calibration = nil
            overlay.hideTarget()
            NSSound(named: "Basso")?.play()
            overlay.showMessage("\(message). Press ⌃⌥K to try again", lead: "Calibration", for: 5)
        }
    }

    // MARK: - Head or hand

    private func startAirMouse() {
        if !visible { setVisible(true, showTip: false) }
        overlay.showMessage("Turn your hand slowly to aim, quickly to cross the screen  ·  ⌃⌥C: middle",
                            lead: "Air mouse", for: 6)
    }

    private func setMode(_ newMode: ControlMode) {
        guard newMode != mode else { return }
        mode = newMode
        prefs.controlMode = newMode
        calibration = nil
        accuracy = nil
        overlay.hideTarget()
        source.recenter()
        airMouse.place()
        resetSmoothing()
        Log.write("mode: \(newMode.rawValue)")
        updateMotion()
    }

    // MARK: - Setup

    private func showSetup(step: SetupModel.Step = .mode) {
        guard recorder == nil else { return }
        calibration = nil
        accuracy = nil
        if visible { setVisible(false) }
        let model = SetupModel(mode: mode, step: step)
        model.onMode = { [weak self] in self?.setMode($0) }
        model.onRecenter = { [weak self] in self?.source.recenter() }
        model.onCalibrate = { [weak self] in
            // In this order the motion keeps running.
            self?.startCalibration()
            self?.setup.close()
        }
        model.onStart = { [weak self] in
            self?.startAirMouse()
            self?.setup.close()
        }
        setup.onClose = { [weak self] in self?.updateMotion() }
        setup.show(model)
        prefs.hasSeenSetup = true
        updateMotion()
        source.recenter()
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
        overlay.showMessage("Turn off \(EarDetection.name): System Settings › your AirPods › \(EarDetection.page)",
                            for: 7)
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false

        let status = NSMenuItem(title: isCalibrated ? statusText : "\(statusText) · not calibrated",
                                action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        menu.addItem(item(visible ? "Hide Pointer" : "Show Pointer", key: "p", action: #selector(toggle)))
        let recenterItem = item("Recenter", key: "c", action: #selector(recenter))
        recenterItem.isEnabled = visible
        menu.addItem(recenterItem)
        menu.addItem(item("Calibrate…", key: "k", action: #selector(startCalibration)))
        let resetItem = NSMenuItem(title: "Reset Calibration", action: #selector(resetCalibration), keyEquivalent: "")
        resetItem.target = self
        resetItem.isEnabled = isCalibrated && mode != .air
        menu.addItem(resetItem)
        menu.addItem(ClosureMenuItem(title: "Set Up…") { [weak self] in self?.showSetup() })

        menu.addItem(.separator())
        for option in ControlMode.allCases {
            let modeItem = ClosureMenuItem(title: option.title) { [weak self] in
                guard let self, option != self.mode else { return }
                let fromHead = self.mode == .head
                self.setMode(option)
                // The hand needs a few things first.
                if self.handBeam == nil, option == .hand || (option == .air && fromHead) {
                    self.showSetup(step: .connect)
                } else if option == .air {
                    self.startAirMouse()
                }
            }
            modeItem.state = option == mode ? .on : .off
            menu.addItem(modeItem)
        }
        menu.addItem(smoothingMenu())
        menu.addItem(displayMenu())
        // Hold ⌥ while opening the menu.
        if NSEvent.modifierFlags.contains(.option) { menu.addItem(recordingMenu()) }

        menu.addItem(.separator())
        let login = ClosureMenuItem(title: "Launch at Login") {
            if let error = LaunchAtLogin.set(!LaunchAtLogin.isEnabled) {
                let alert = NSAlert()
                alert.messageText = "Launch at Login"
                alert.informativeText = "PointerPods needs to be in /Applications or ~/Applications for this.\n(\(error))"
                alert.runModal()
            }
        }
        login.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(login)
        menu.addItem(NSMenuItem(title: "Quit PointerPods", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
    }

    /// A menu item with a ⌃⌥ shortcut (the same as the global hotkey).
    private func item(_ title: String, key: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = [.control, .option]
        item.target = self
        return item
    }

    private func recordingMenu() -> NSMenuItem {
        let parent = NSMenuItem(title: "Record Gestures", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.autoenablesItems = false
        for (part, title) in GestureRecorder.parts {
            let item = ClosureMenuItem(title: "\(part). \(title)") { [weak self] in self?.startRecording(part: part) }
            item.isEnabled = recorder == nil
            sub.addItem(item)
        }
        for (title, targets) in [("4. Pointing Accuracy (18 rings)", AccuracyTest.short),
                                 ("5. Pointing Accuracy (50 rings)", AccuracyTest.long())] {
            let test = ClosureMenuItem(title: title) { [weak self] in self?.startAccuracyTest(targets) }
            test.isEnabled = recorder == nil && mode != .air  // the test is about where the AirPod points
            sub.addItem(test)
        }
        sub.addItem(.separator())
        sub.addItem(ClosureMenuItem(title: "Show Recordings in Finder") {
            try? FileManager.default.createDirectory(at: GestureRecorder.folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(GestureRecorder.folder)
        })
        parent.submenu = sub
        return parent
    }

    private func smoothingMenu() -> NSMenuItem {
        let parent = NSMenuItem(title: "Smoothing", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for option in Smoothing.allCases {
            let item = ClosureMenuItem(title: option.title) { [weak self] in self?.setSmoothing(option) }
            item.state = option == prefs.smoothing ? .on : .off
            sub.addItem(item)
        }
        parent.submenu = sub
        return parent
    }

    private func displayMenu() -> NSMenuItem {
        var options: [(title: String, id: UInt32?)] = [("Automatic", nil)]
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
