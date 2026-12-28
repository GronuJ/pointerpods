import AppKit
import Observation
import PointerCore
import SwiftUI

/// Walks through everything the pointer needs, one step at a time. Each step checks itself with
/// the motion the AirPods really send.
@MainActor @Observable
final class SetupModel {
    enum Step { case mode, connect, earDetection, hold, calibrate }

    var mode: ControlMode
    private(set) var step: Step
    /// Where the dot is in the ring, -1…1 to the right and up.
    private(set) var dot = CGPoint.zero
    private(set) var receiving = false
    /// Motion has kept coming for a few seconds since this step began.
    private(set) var steady = false
    /// No motion for a while in this step.
    private(set) var silent = false
    private(set) var earDetectionOn: Bool?
    private(set) var switching = false
    private(set) var switchFailed = false

    @ObservationIgnored var onRecenter: () -> Void = {}
    @ObservationIgnored var onMode: (ControlMode) -> Void = { _ in }
    @ObservationIgnored var onCalibrate: () -> Void = {}
    @ObservationIgnored private var lastSample = Date.distantPast
    @ObservationIgnored private var motionSince: Date?
    @ObservationIgnored private var stepStart = Date()

    init(mode: ControlMode, step: Step = .mode) {
        self.mode = mode
        self.step = step
    }

    var steps: [Step] { mode == .hand ? [.mode, .connect, .earDetection, .hold, .calibrate] : [.mode, .connect, .calibrate] }
    var number: Int { (steps.firstIndex(of: step) ?? 0) + 1 }

    var canContinue: Bool {
        switch step {
        case .mode, .earDetection: true
        case .connect: receiving
        case .hold: steady
        case .calibrate: receiving
        }
    }

    func next() {
        if step == .mode { onMode(mode) }
        if step == .calibrate { onCalibrate() } else { go(1) }
    }
    func back() { go(-1) }

    private func go(_ by: Int) {
        let i = number - 1 + by
        guard steps.indices.contains(i) else { return }
        step = steps[i]
        stepStart = Date()
        motionSince = nil
        (steady, silent, switchFailed) = (false, false, false)
        onRecenter()
        check()
    }

    func feed(_ sample: MotionSample) {
        let now = Date()
        if now.timeIntervalSince(lastSample) > 1 { motionSince = nil }
        lastSample = now
        motionSince = motionSince ?? now
        let p = PointerMapper.point(rotation: sample.rotation, axes: .defaults(gravity: sample.gravity, sensitivity: .medium),
                                    in: CGRect(x: -1, y: -1, width: 2, height: 2))
        dot = p
    }

    /// Called a few times a second while the window is open.
    func check() {
        let now = Date(), quiet = now.timeIntervalSince(lastSample)
        receiving = quiet < 1
        steady = receiving && motionSince.map { now.timeIntervalSince($0) > 4 } == true
        silent = min(quiet, now.timeIntervalSince(stepStart)) > 4
        if step == .earDetection, !switching { earDetectionOn = EarDetection.isOn }
    }

    func setEarDetection(_ on: Bool) {
        switching = true
        switchFailed = false
        Task {
            switchFailed = await !EarDetection.set(on)
            switching = false
            check()
        }
    }

    func openBluetoothSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") { NSWorkspace.shared.open(url) }
    }
}

@MainActor
final class SetupController: NSObject, NSWindowDelegate {
    private(set) var model: SetupModel?
    private var window: NSWindow?
    private var timer: Timer?
    var onClose: () -> Void = {}

    func show(_ model: SetupModel) {
        close()
        self.model = model
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Set Up PointerPods"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Theme.graphite
        let view = NSHostingView(rootView: SetupView(model: model))
        view.safeAreaRegions = []  // the content runs under the title bar
        window.contentView = view
        window.setContentSize(SetupView.size)
        window.delegate = self
        window.center()
        self.window = window
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.model?.check() }
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        (timer, window, model) = (nil, nil, nil)
        onClose()
    }
}

// MARK: - Views

struct SetupView: View {
    static let size = CGSize(width: 640, height: 400)
    @Bindable var model: SetupModel

    private var ink: Color { Color(nsColor: Theme.ink) }
    private var muted: Color { Color(nsColor: Theme.muted) }

    var body: some View {
        HStack(spacing: 0) {
            picture.frame(width: 250).frame(maxHeight: .infinity).background(.black.opacity(0.25))
            VStack(alignment: .leading, spacing: 12) {
                Text("\(model.number) / \(model.steps.count)").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(muted)
                Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
                content.font(.system(size: 14)).foregroundStyle(muted).lineSpacing(3)
                Spacer(minLength: 0)
                HStack {
                    if model.number > 1 { Button("Back") { model.back() }.buttonStyle(Quiet()) }
                    Spacer()
                    Button(model.step == .calibrate ? "Calibrate" : "Continue") { model.next() }
                        .buttonStyle(Solid()).keyboardShortcut(.defaultAction).disabled(!model.canContinue)
                }
            }
            .padding(28)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: Theme.graphite))
        .environment(\.colorScheme, .dark)
    }

    private var title: String {
        switch model.step {
        case .mode: "How do you want to point?"
        case .connect: "Put your AirPods in"
        case .earDetection: "Turn off \(EarDetection.name)"
        case .hold: "Take one AirPod in your hand"
        case .calibrate: model.mode == .hand ? "Hold it like a laser pointer" : "Sit or stand as you will present"
        }
    }

    @ViewBuilder private var content: some View {
        switch model.step {
        case .mode:
            choice(.head, "With your head", "Both AirPods stay in. The dot goes where you look.")
            choice(.hand, "With an AirPod in your hand", "Hold one like a laser pointer. Tap or flick it to change slides.")
        case .connect:
            Text("Move your head. The dot should follow.")
            status(model.receiving, "Your AirPods are sending motion",
                   model.silent ? "Nothing yet. Check that they are connected to this Mac, and allow Motion access if macOS asks." : "Waiting for your AirPods…")
        case .earDetection:
            Text("While it is on, an AirPod goes silent as soon as it leaves your ear. With it off, music no longer pauses when you take one out.")
            if model.earDetectionOn == false {
                status(true, "It is off", "")
                Button("Turn It Back On") { model.setEarDetection(true) }.buttonStyle(Quiet()).disabled(model.switching)
            } else {
                HStack(spacing: 10) {
                    Button(model.switching ? "Turning Off…" : "Turn Off for Me") { model.setEarDetection(false) }.buttonStyle(Solid()).disabled(model.switching)
                    Button("Open Bluetooth Settings") { model.openBluetoothSettings() }.buttonStyle(Quiet())
                }
                Text(model.switchFailed ? "macOS did not switch it. Open Bluetooth Settings, click ⓘ next to your AirPods and turn it off there."
                                        : "macOS asks once whether PointerPods may use Bluetooth.")
                    .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
        case .hold:
            Text("Put the other one in the case and close it, so the Mac follows the one in your hand. Then move it around.")
            status(model.steady, "It keeps sending motion",
                   model.silent ? "It has gone silent. \(EarDetection.name) is probably still on: go back one step." : "Checking for a few seconds…")
        case .calibrate:
            Text(model.mode == .hand
                 ? "Rings appear on the screen, one after the other. Point at each with your whole arm and hold still until it closes."
                 : "Rings appear on the screen, one after the other. Look at each and hold still until it closes.")
            Text("Later, ⌃⌥P shows and hides the dot and ⌃⌥C brings it back to the middle.")
        }
    }

    private func choice(_ mode: ControlMode, _ title: String, _ detail: String) -> some View {
        Button { model.mode = mode } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(ink)
                Text(detail).font(.system(size: 13)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(model.mode == mode ? 0.1 : 0.03), in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(model.mode == mode ? 0.9 : 0.18)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(model.mode == mode ? .isSelected : [])
    }

    private func status(_ done: Bool, _ yes: String, _ no: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dotted")
            Text(done ? yes : no).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(done ? ink : muted).padding(.top, 4)
    }

    // MARK: Pictures

    @ViewBuilder private var picture: some View {
        switch model.step {
        case .earDetection: SettingsPicture(on: model.earDetectionOn != false)
        case .mode: Ring(dot: .zero, live: true)
        case .connect, .hold, .calibrate: Ring(dot: model.dot, live: model.receiving)
        }
    }
}

/// The app's motif, moving with the AirPods.
private struct Ring: View {
    let dot: CGPoint, live: Bool
    var body: some View {
        let r = 78.0, far = max(1, hypot(dot.x, dot.y))
        ZStack {
            Circle().strokeBorder(.white.opacity(live ? 0.9 : 0.28), lineWidth: 3)
            Circle().fill(Color(nsColor: Theme.laser)).frame(width: 22, height: 22).opacity(live ? 1 : 0)
                .offset(x: dot.x / far * (r - 20), y: -dot.y / far * (r - 20))
        }
        .frame(width: r * 2, height: r * 2).accessibilityHidden(true)
    }
}

/// Where the switch is in System Settings.
private struct SettingsPicture: View {
    let on: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row { Image(systemName: "airpodspro"); Text("AirPods"); Spacer(); Image(systemName: "info.circle").foregroundStyle(.white) }
            Image(systemName: "arrow.down").frame(maxWidth: .infinity).foregroundStyle(.white.opacity(0.4))
            row {
                Text(EarDetection.name).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Capsule().fill(.white.opacity(on ? 0.75 : 0.18)).frame(width: 34, height: 20)
                    .overlay(alignment: on ? .trailing : .leading) { Circle().fill(on ? Color(nsColor: Theme.graphite) : .white).padding(2) }
            }
        }
        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).padding(20)
        .animation(.easeOut(duration: 0.25), value: on).accessibilityHidden(true)
    }
    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 8, content: content).padding(.horizontal, 12).frame(minHeight: 44)
            .background(.white.opacity(0.07), in: .rect(cornerRadius: 10))
    }
}

/// White on graphite: blue is only for the laser.
private struct Solid: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(nsColor: Theme.graphite))
            .padding(.horizontal, 16).frame(height: 32).background(.white.opacity(configuration.isPressed ? 0.75 : 1), in: .capsule).opacity(enabled ? 1 : 0.3)
    }
}
private struct Quiet: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(configuration.isPressed ? 0.5 : 0.85))
            .padding(.horizontal, 14).frame(height: 32).overlay(RoundedRectangle(cornerRadius: 16, style: .circular).strokeBorder(.white.opacity(0.28))).contentShape(.capsule)
    }
}
